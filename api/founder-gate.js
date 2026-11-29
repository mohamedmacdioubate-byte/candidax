// Porte d'entrée de l'espace Fondateur : sans clé d'accès valide, la page n'existe pas (404 identique à une page inconnue).
// Couche SUPPLÉMENTAIRE : la vraie protection reste côté base (is_founder + MFA).
// Verrouillage : FOUNDER_GATE_SEALED=1 => plus aucun nouvel appareil ne peut entrer, même avec la clé. Seuls les appareils déjà enregistrés (cookie signé, lié au navigateur) passent.
// Variable Vercel : FOUNDER_ACCESS_KEY (min. 20 caractères). Non définie => porte ouverte (comportement d'avant), à configurer.
import { createHmac, timingSafeEqual } from 'node:crypto';

const fails = new Map();
const TTL = 180 * 86400; // appareil enregistré : 180 jours
function eq(a, b) { const x = Buffer.from(String(a)), y = Buffer.from(String(b)); return x.length === y.length && timingSafeEqual(x, y); }
function sign(key, exp, ua) { return exp + '.' + createHmac('sha256', key).update('cdx-fg:' + exp + ':' + (ua || '')).digest('hex'); }
function cookieOk(key, raw, ua) {
  const m = /(?:^|;\s*)cdx_fg=([0-9]+\.[0-9a-f]{64})/.exec(raw || ''); if (!m) return false;
  const exp = parseInt(m[1].split('.')[0], 10); if (!(exp > Date.now() / 1000)) return false;
  return eq(m[1], sign(key, exp, ua));
}
function notFound(res) { res.status(404).setHeader('Content-Type', 'text/plain; charset=utf-8'); res.setHeader('X-Robots-Tag', 'noindex'); return res.end('The page could not be found'); }

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store, max-age=0'); res.setHeader('X-Robots-Tag', 'noindex, nofollow');
  const key = process.env.FOUNDER_ACCESS_KEY || '';
  const ip = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim() || 'x';
  const url = new URL(req.url, 'https://x');
  if (key && key.length >= 20) {
    const ua = String(req.headers['user-agent'] || '').slice(0, 300);
    const sealed = process.env.FOUNDER_GATE_SEALED === '1';
    if (!cookieOk(key, req.headers.cookie, ua)) {
      if (sealed) return notFound(res); // porte verrouillée : même la bonne clé est refusée
      const k = url.searchParams.get('k');
      const now = Date.now(), a = (fails.get(ip) || []).filter(t => now - t < 600000);
      if (a.length >= 8) return notFound(res);
      if (k && eq(k, key)) {
        const exp = Math.floor(now / 1000) + TTL;
        res.setHeader('Set-Cookie', 'cdx_fg=' + sign(key, exp, ua) + '; Path=/; Max-Age=' + TTL + '; HttpOnly; Secure; SameSite=Strict');
        res.statusCode = 302; res.setHeader('Location', '/founder'); return res.end();
      }
      a.push(now); fails.set(ip, a);
      return notFound(res);
    }
  }
  try {
    const r = await fetch('https://' + req.headers.host + '/app.html');
    const html = await r.text();
    res.status(200).setHeader('Content-Type', 'text/html; charset=utf-8');
    return res.end(html);
  } catch (e) { return notFound(res); }
}
