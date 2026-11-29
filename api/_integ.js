// Utilitaires d'intégration (clés API, webhooks sortants). Le préfixe _ empêche Vercel d'en faire une route publique.
import crypto from 'node:crypto';
import https from 'node:https';
import http from 'node:http';
import dns from 'node:dns';
import net from 'node:net';
import { sbService } from './_stripe.js';

export function hashKey(k) { return crypto.createHash('sha256').update(String(k), 'utf8').digest('hex'); }

// Adresse interne / privée / réservée => refusée (protection SSRF)
export function isPrivateIp(ip) {
  const v = net.isIP(ip);
  if (v === 4) {
    const [a, b] = ip.split('.').map(Number);
    return a === 0 || a === 10 || a === 127 || a >= 224 || (a === 100 && b >= 64 && b <= 127) || (a === 169 && b === 254) ||
      (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168) || (a === 192 && b === 0) || (a === 198 && (b === 18 || b === 19));
  }
  if (v === 6) {
    const s = ip.toLowerCase();
    if (s === '::' || s === '::1') return true;
    const m = s.match(/^::ffff:(\d+\.\d+\.\d+\.\d+)$/); if (m) return isPrivateIp(m[1]);
    return /^f[cd]/.test(s) || /^fe[89ab]/.test(s) || /^ff/.test(s);
  }
  return true;
}

// POST JSON sans suivre les redirections ; la résolution DNS est contrôlée au moment de la connexion
export function postWebhook(url, body, headers, opts) {
  opts = opts || {};
  return new Promise((resolve) => {
    let u; try { u = new URL(url); } catch (e) { return resolve({ ok: false, status: 0, error: 'URL invalide' }); }
    if (u.protocol !== 'https:' && !(opts.allowHttp && u.protocol === 'http:')) return resolve({ ok: false, status: 0, error: 'HTTPS obligatoire' });
    if (u.username || u.password) return resolve({ ok: false, status: 0, error: 'URL avec identifiants refusée' });
    const lit = u.hostname.replace(/^\[|\]$/g, '');
    if (net.isIP(lit) && !opts.allowPrivate && isPrivateIp(lit)) return resolve({ ok: false, status: 0, error: 'Adresse interne refusée' });
    const mod = u.protocol === 'https:' ? https : http;
    const lookup = (host, o, cb) => {
      if (typeof o === 'function') { cb = o; o = {}; }
      dns.lookup(host, { all: true }, (err, addrs) => {
        if (err) return cb(err);
        if (!opts.allowPrivate && addrs.some(a => isPrivateIp(a.address))) return cb(new Error('Adresse interne refusée'));
        if (o && o.all) return cb(null, addrs);
        cb(null, addrs[0].address, addrs[0].family);
      });
    };
    const req = mod.request({
      method: 'POST', hostname: u.hostname, port: u.port || undefined, path: u.pathname + u.search, lookup,
      headers: Object.assign({ 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(body), 'User-Agent': 'Candidax-Webhooks/1.0' }, headers),
      timeout: opts.timeout || 8000
    }, (res) => {
      res.resume();
      res.on('end', () => resolve({ ok: res.statusCode >= 200 && res.statusCode < 300, status: res.statusCode, error: res.statusCode >= 300 ? 'HTTP ' + res.statusCode : '' }));
    });
    req.on('timeout', () => { req.destroy(new Error('Délai dépassé')); });
    req.on('error', (e) => resolve({ ok: false, status: 0, error: String(e.message || e).slice(0, 200) }));
    req.write(body); req.end();
  });
}

export function signature(secret, ts, body) {
  return 't=' + ts + ',v1=' + crypto.createHmac('sha256', secret).update(ts + '.' + body).digest('hex');
}

// Envoie les livraisons dues (toutes les organisations si org est vide)
export async function dispatchDue(org, opts) {
  const due = await sbService('webhook_claim', { p_org: org || null, p_limit: 20 });
  let sent = 0, failed = 0;
  await Promise.all((Array.isArray(due) ? due : []).map(async (d) => {
    const body = JSON.stringify({ id: 'evt_' + d.id, type: d.type, created_at: d.created_at, data: d.payload });
    const ts = Math.floor(Date.now() / 1000);
    const r = await postWebhook(d.url, body, {
      'X-Candidax-Event': d.type, 'X-Candidax-Delivery': String(d.id), 'X-Candidax-Signature': signature(d.secret, ts, body)
    }, opts);
    try { await sbService('webhook_report', { p_id: d.id, p_ok: r.ok, p_status: r.status || null, p_error: r.error || null }); } catch (e) {}
    if (r.ok) sent++; else failed++;
  }));
  return { sent, failed };
}

// Authentifie une requête de l'API publique ; répond directement en cas d'échec
export async function apiAuth(req, res, scope) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'GET') { res.status(405).json({ error: 'method_not_allowed' }); return null; }
  const h = req.headers.authorization || '';
  const key = h.startsWith('Bearer ') ? h.slice(7).trim() : '';
  if (!/^cdx_live_[0-9a-f]{64}$/.test(key)) { res.status(401).json({ error: 'invalid_key' }); return null; }
  let c;
  try { c = await sbService('api_key_check', { p_hash: hashKey(key) }); } catch (e) { res.status(500).json({ error: 'server_error' }); return null; }
  if (!c || !c.ok) {
    const code = c && c.error === 'rate_limited' ? 429 : c && c.error === 'feature_locked' ? 403 : 401;
    if (code === 429) res.setHeader('Retry-After', '60');
    res.status(code).json({ error: (c && c.error) || 'invalid_key' }); return null;
  }
  if (!Array.isArray(c.scopes) || c.scopes.indexOf(scope) < 0) { res.status(403).json({ error: 'insufficient_scope' }); return null; }
  return c;
}

export function pageParams(q) {
  const limit = Math.min(Math.max(parseInt(q.limit, 10) || 50, 1), 100);
  const offset = Math.max(parseInt(q.offset, 10) || 0, 0);
  return { limit, offset };
}
