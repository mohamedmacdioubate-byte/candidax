// CANDIDAX AI Hub — routage entre fournisseurs IA gratuits (Gemini, Groq, Mistral, OpenRouter, Ollama).
// Règles : clés uniquement côté serveur (chiffrées en base), aucun appel payant sans autorisation explicite du fondateur,
// plafonds gratuits appliqués avant chaque appel, blocage automatique à l'épuisement, bascule automatique en cas de panne.
// Aucune route d'achat de crédits ni de recharge n'existe dans ce code.
import crypto from 'node:crypto';
import https from 'node:https';
import http from 'node:http';
import dns from 'node:dns';
import net from 'node:net';
import { sbService } from './_stripe.js';
import { isPrivateIp } from './_integ.js';

export const PROVIDER_IDS = ['gemini', 'groq', 'mistral', 'openrouter', 'ollama'];
export const LABELS = { gemini: 'Google Gemini', groq: 'Groq', mistral: 'Mistral', openrouter: 'OpenRouter', ollama: 'Ollama (local)' };
const ENV_KEY = { gemini: 'GEMINI_API_KEY', groq: 'GROQ_API_KEY', mistral: 'MISTRAL_API_KEY', openrouter: 'OPENROUTER_API_KEY', ollama: 'OLLAMA_API_KEY' };
// Plafonds de sécurité utilisés si le fondateur laisse 0 en mode gratuit (jamais « illimité » par défaut pour un service cloud)
export const DEFAULT_CAPS = { gemini: { day: 200, month: 5000, minute: 10 }, groq: { day: 500, month: 10000, minute: 20 }, mistral: { day: 500, month: 10000, minute: 20 }, openrouter: { day: 50, month: 1000, minute: 10 }, ollama: { day: 0, month: 0, minute: 0 } };
const ROLE_RANK = { primary: 1, secondary: 2, fallback: 3 };
const TEST = () => process.env.NODE_ENV === 'test';
const BASES = {
  gemini: 'https://generativelanguage.googleapis.com/v1beta/models/',
  groq: 'https://api.groq.com/openai/v1/chat/completions',
  mistral: 'https://api.mistral.ai/v1/chat/completions',
  openrouter: 'https://openrouter.ai/api/v1/chat/completions'
};
const base = id => (TEST() && process.env['HUB_TEST_' + id.toUpperCase()]) || BASES[id];

// ---------- Chiffrement des clés (AES-256-GCM) ----------
let _k = null, _ks = '';
function secretKey() {
  const s = process.env.AI_HUB_SECRET || '';
  if (s.length < 16) return null;
  if (_k && _ks === s) return _k;
  _k = crypto.scryptSync(s, 'candidax-ai-hub', 32); _ks = s; return _k;
}
export const secretConfigured = () => !!secretKey();
export function encryptKey(plain) {
  const k = secretKey(); if (!k) throw new Error('AI_HUB_SECRET manquante (16 caractères minimum)');
  const iv = crypto.randomBytes(12), c = crypto.createCipheriv('aes-256-gcm', k, iv);
  const ct = Buffer.concat([c.update(String(plain), 'utf8'), c.final()]);
  return 'v1:' + iv.toString('base64') + ':' + c.getAuthTag().toString('base64') + ':' + ct.toString('base64');
}
export function decryptKey(enc) {
  const k = secretKey(); if (!k) throw new Error('AI_HUB_SECRET manquante');
  const p = String(enc).split(':'); if (p.length !== 4 || p[0] !== 'v1') throw new Error('format');
  const d = crypto.createDecipheriv('aes-256-gcm', k, Buffer.from(p[1], 'base64')); d.setAuthTag(Buffer.from(p[2], 'base64'));
  return Buffer.concat([d.update(Buffer.from(p[3], 'base64')), d.final()]).toString('utf8');
}

// ---------- Configuration (cache court) ----------
let _cache = null, _cacheAt = 0;
export function resetCache() { _cache = null; _cacheAt = 0; }
export async function loadConfig(force) {
  if (!force && _cache && Date.now() - _cacheAt < 8000) return _cache;
  const rows = await sbService('ai_hub_config', {});
  if (!Array.isArray(rows)) throw new Error('AI Hub non initialisé (script 23 à exécuter)');
  _cache = rows; _cacheAt = Date.now(); return rows;
}
export function resolveSecret(p) {
  if (p.key_enc) { try { return { key: decryptKey(p.key_enc), source: 'db' }; } catch (e) { return { key: '', source: 'db_error' }; } }
  const env = process.env[ENV_KEY[p.id]] || '';
  return env ? { key: env, source: 'env' } : { key: '', source: 'none' };
}
export function resolveBase(p) { return p.base_url || (p.id === 'ollama' ? (process.env.OLLAMA_BASE_URL || '') : ''); }
export function effectiveCaps(p) {
  const d = DEFAULT_CAPS[p.id] || { day: 0, month: 0, minute: 0 }, free = p.mode !== 'paid_ok';
  return { day: p.daily_limit > 0 ? p.daily_limit : (free ? d.day : 0), month: p.monthly_limit > 0 ? p.monthly_limit : (free ? d.month : 0), minute: p.minute_limit > 0 ? p.minute_limit : (free ? d.minute : 0) };
}

// ---------- Éligibilité : le Hub ne fait jamais un appel qui violerait une règle gratuite ----------
const minuteHits = new Map();
function minuteCount(id) { const n = Date.now(); const a = (minuteHits.get(id) || []).filter(t => n - t < 60000); minuteHits.set(id, a); return a.length; }
export function eligibility(p, opts) {
  opts = opts || {};
  if (p.role === 'off' && !opts.force) return 'désactivé';
  if (p.id === 'ollama') { if (!resolveBase(p)) return 'adresse Ollama manquante'; }
  else if (!resolveSecret(p).key) return 'clé manquante';
  if (!opts.ignoreBlock && p.blocked_until && new Date(p.blocked_until).getTime() > Date.now()) return 'bloqué : ' + (p.blocked_reason || 'indisponible');
  if (p.id === 'openrouter' && p.mode !== 'paid_ok' && !/:free$/.test(p.model || '')) return 'modèle payant interdit en mode gratuit';
  const c = effectiveCaps(p), today = (p.today && p.today.requests) || 0, month = Number(p.month_requests) || 0;
  if (c.day > 0 && today >= c.day) return 'quota journalier atteint (' + today + '/' + c.day + ')';
  if (c.month > 0 && month >= c.month) return 'quota mensuel atteint (' + month + '/' + c.month + ')';
  if (c.minute > 0 && minuteCount(p.id) >= c.minute) return 'limite par minute atteinte';
  return '';
}

// ---------- HTTP ----------
function safeRequest(url, init, timeout) {
  return new Promise((resolve, reject) => {
    let u; try { u = new URL(url); } catch (e) { return reject(Object.assign(new Error('URL invalide'), { status: 0 })); }
    const t = TEST();
    if (u.protocol !== 'https:' && !(t && u.protocol === 'http:')) return reject(Object.assign(new Error('HTTPS obligatoire'), { status: 0 }));
    if (u.username || u.password) return reject(Object.assign(new Error('URL avec identifiants refusée'), { status: 0 }));
    const lit = u.hostname.replace(/^\[|\]$/g, '');
    if (!t && net.isIP(lit) && isPrivateIp(lit)) return reject(Object.assign(new Error('Adresse interne refusée'), { status: 0 }));
    const lookup = (host, o, cb) => {
      if (typeof o === 'function') { cb = o; o = {}; }
      dns.lookup(host, { all: true }, (err, addrs) => {
        if (err) return cb(err);
        if (!t && addrs.some(a => isPrivateIp(a.address))) return cb(new Error('Adresse interne refusée'));
        if (o && o.all) return cb(null, addrs); cb(null, addrs[0].address, addrs[0].family);
      });
    };
    const body = init.body || '';
    const req = (u.protocol === 'https:' ? https : http).request({ method: 'POST', hostname: u.hostname, port: u.port || undefined, path: u.pathname + u.search, lookup, timeout: timeout || 15000,
      headers: Object.assign({ 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(body) }, init.headers) }, res => {
      let n = 0; const ch = [];
      res.on('data', c => { n += c.length; if (n > 2000000) { req.destroy(new Error('Réponse trop volumineuse')); } else ch.push(c); });
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, text: Buffer.concat(ch).toString('utf8') }));
    });
    req.on('timeout', () => req.destroy(Object.assign(new Error('Délai dépassé'), { timeout: true })));
    req.on('error', e => reject(Object.assign(new Error(String(e.message || e).slice(0, 200)), { status: 0 })));
    req.write(body); req.end();
  });
}
const J = t => { try { return JSON.parse(t); } catch (e) { return null; } };
const errMsg = j => (j && ((j.error && (j.error.message || (typeof j.error === 'string' ? j.error : ''))) || j.message)) || '';

// ---------- Adaptateurs ----------
async function callOpenAICompat(url, key, model, system, messages, max_tokens, extraHeaders) {
  const m = []; if (system) m.push({ role: 'system', content: system }); messages.forEach(x => m.push({ role: x.role, content: x.content }));
  const r = await safeRequest(url, { headers: Object.assign({ Authorization: 'Bearer ' + key }, extraHeaders || {}), body: JSON.stringify({ model, messages: m, max_tokens }) });
  const j = J(r.text);
  if (r.status !== 200) throw Object.assign(new Error(errMsg(j) || 'HTTP ' + r.status), { status: r.status, body: r.text, headers: r.headers });
  const text = j && j.choices && j.choices[0] && j.choices[0].message ? (j.choices[0].message.content || '') : '';
  if (!text) throw Object.assign(new Error('Réponse vide'), { status: 502 });
  return { text, tin: (j.usage && j.usage.prompt_tokens) || 0, tout: (j.usage && j.usage.completion_tokens) || 0, model: j.model || model };
}
const ADAPTERS = {
  async gemini(p, key, a) {
    const url = base('gemini') + encodeURIComponent(p.model) + ':generateContent';
    const body = { contents: a.messages.map(m => ({ role: m.role === 'assistant' ? 'model' : 'user', parts: [{ text: m.content }] })), generationConfig: { maxOutputTokens: a.max_tokens } };
    if (a.system) body.systemInstruction = { parts: [{ text: a.system }] };
    const r = await safeRequest(url, { headers: { 'x-goog-api-key': key }, body: JSON.stringify(body) });
    const j = J(r.text);
    if (r.status !== 200) throw Object.assign(new Error(errMsg(j) || 'HTTP ' + r.status), { status: r.status, body: r.text, headers: r.headers });
    const parts = j && j.candidates && j.candidates[0] && j.candidates[0].content && j.candidates[0].content.parts;
    const text = (parts || []).map(x => x.text || '').join('');
    if (!text) throw Object.assign(new Error('Réponse vide ou bloquée par le filtre du fournisseur'), { status: 502 });
    const u = j.usageMetadata || {};
    return { text, tin: u.promptTokenCount || 0, tout: u.candidatesTokenCount || 0, model: p.model };
  },
  groq: (p, key, a) => callOpenAICompat(base('groq'), key, p.model, a.system, a.messages, a.max_tokens),
  mistral: (p, key, a) => callOpenAICompat(base('mistral'), key, p.model, a.system, a.messages, a.max_tokens),
  openrouter: (p, key, a) => callOpenAICompat(base('openrouter'), key, p.model, a.system, a.messages, a.max_tokens, { 'X-Title': 'Candidax' }),
  async ollama(p, key, a) {
    const root = resolveBase(p).replace(/\/+$/, '');
    const m = []; if (a.system) m.push({ role: 'system', content: a.system }); a.messages.forEach(x => m.push({ role: x.role, content: x.content }));
    const r = await safeRequest(root + '/api/chat', { headers: key ? { Authorization: 'Bearer ' + key } : {}, body: JSON.stringify({ model: p.model, messages: m, stream: false, options: { num_predict: a.max_tokens } }) }, 60000);
    const j = J(r.text);
    if (r.status !== 200) throw Object.assign(new Error(errMsg(j) || 'HTTP ' + r.status), { status: r.status, body: r.text, headers: r.headers });
    const text = j && j.message && j.message.content || '';
    if (!text) throw Object.assign(new Error('Réponse vide'), { status: 502 });
    return { text, tin: j.prompt_eval_count || 0, tout: j.eval_count || 0, model: p.model };
  }
};

// ---------- Classification d'erreur => blocage éventuel ----------
function nextUtcMidnight() { const d = new Date(); return new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1, 0, 5, 0)); }
export function classify(e) {
  const s = e.status || 0, txt = ((e.body || '') + ' ' + (e.message || '')).slice(0, 2000);
  const now = Date.now(), plus = ms => new Date(now + ms);
  if (s === 402 || /insufficient[_ ](credit|fund|balance)|payment required|billing|add (a )?credit/i.test(txt)) return { until: plus(86400000), reason: 'Crédit/paiement requis — jamais utilisé automatiquement' };
  if (s === 429) {
    if (/per[ _-]?day|daily|PerDay|\bTPD\b|\bRPD\b|free-models-per-day|quota.*(exceeded|exhausted)/i.test(txt)) return { until: nextUtcMidnight(), reason: 'Quota gratuit journalier épuisé' };
    const ra = parseInt(e.headers && e.headers['retry-after'], 10);
    return { until: plus(Math.min(Math.max(ra > 0 ? ra * 1000 : 60000, 15000), 3600000)), reason: 'Limite de débit atteinte' };
  }
  if (s === 401 || s === 403) return { until: plus(6 * 3600000), reason: 'Clé refusée par le fournisseur (invalide ou sans droit)' };
  if (s === 0 || s >= 500) return { until: plus(120000), reason: e.timeout ? 'Délai dépassé' : 'Fournisseur indisponible' };
  return null;   // 400/404 : réglage (modèle…) à corriger, pas de blocage
}

async function record(p, ok, res, e, block) {
  try {
    await sbService('ai_hub_record', { p_provider: p.id, p_ok: ok, p_in: ok ? res.tin : 0, p_out: ok ? res.tout : 0, p_error: ok ? null : String(e && e.message || 'Erreur').slice(0, 300), p_block_until: block ? block.until.toISOString() : null, p_reason: block ? block.reason : null });
  } catch (x) {}
  p.today = p.today || {}; p.today.requests = (p.today.requests || 0) + 1; p.month_requests = (Number(p.month_requests) || 0) + 1;
  if (block) { p.blocked_until = block.until.toISOString(); p.blocked_reason = block.reason; }
  else if (ok && p.blocked_until && new Date(p.blocked_until) <= new Date()) { p.blocked_until = null; p.blocked_reason = null; }
}

async function attempt(p, args) {
  const sec = resolveSecret(p);
  const hits = minuteHits.get(p.id) || []; hits.push(Date.now()); minuteHits.set(p.id, hits);
  try {
    const res = await ADAPTERS[p.id](p, sec.key, args);
    await record(p, true, res); return res;
  } catch (e) {
    const block = classify(e);
    await record(p, false, null, e, block);
    throw Object.assign(e, { block });
  }
}

export async function complete(args, opts) {
  opts = opts || {};
  const cfg = await loadConfig(opts.force !== undefined);
  let list = cfg.filter(p => PROVIDER_IDS.indexOf(p.id) >= 0);
  if (opts.only) list = list.filter(p => p.id === opts.only);
  else list = list.filter(p => ROLE_RANK[p.role]).sort((a, b) => (ROLE_RANK[a.role] - ROLE_RANK[b.role]) || (a.priority - b.priority));
  const skipped = [], failed = [];
  for (const p of list) {
    const why = eligibility(p, { force: !!opts.only, ignoreBlock: !!opts.ignoreBlock });
    if (why) { skipped.push(LABELS[p.id] + ' : ' + why); continue; }
    if (failed.length >= 3) break;
    try {
      const r = await attempt(p, args);
      if (failed.length) { try { await sbService('ai_hub_event', { p_provider: failed[0].id, p_kind: 'fallback', p_message: 'Bascule ' + LABELS[failed[0].id] + ' → ' + LABELS[p.id] }); } catch (x) {} }
      return Object.assign({ provider: p.id, attempts: failed.length + 1 }, r);
    } catch (e) { failed.push({ id: p.id, message: e.message }); }
  }
  const err = new Error('Aucune IA gratuite disponible pour le moment.'); err.status = 503; err.details = skipped.concat(failed.map(f => LABELS[f.id] + ' : ' + f.message)); throw err;
}

// Test d'un fournisseur précis (ignore le blocage, respecte les plafonds gratuits)
export async function testProvider(id) {
  const t0 = Date.now();
  try {
    const r = await complete({ system: 'Réponds uniquement par le mot OK.', messages: [{ role: 'user', content: 'Test' }], max_tokens: 16 }, { only: id, force: true, ignoreBlock: true });
    let warning = '';
    if (id === 'openrouter') {
      try {
        const cfg = await loadConfig(); const p = cfg.find(x => x.id === 'openrouter'); const k = resolveSecret(p).key;
        const rr = await fetch((TEST() && process.env.HUB_TEST_OPENROUTER_KEY) || 'https://openrouter.ai/api/v1/auth/key', { headers: { Authorization: 'Bearer ' + k } });
        const j = await rr.json(); if (j && j.data && j.data.is_free_tier === false) warning = 'Ce compte OpenRouter a déjà acheté des crédits : seuls les modèles « :free » sont utilisés, mais désactivez la recharge automatique chez OpenRouter.';
      } catch (e) {}
    }
    return { ok: true, ms: Date.now() - t0, text: String(r.text).slice(0, 60), model: r.model, warning };
  } catch (e) { return { ok: false, ms: Date.now() - t0, error: e.message, details: e.details || [] }; }
}
