// Serveurs de relais pour les appels audio/vidéo (WebRTC). Sans TURN configuré : STUN public seulement (peut échouer sur certains réseaux).
// Variables Vercel (facultatives) : TURN_URLS (séparées par des virgules, ex. turn:turn.exemple.com:3478,turns:turn.exemple.com:5349), TURN_USERNAME, TURN_CREDENTIAL.
const hits = new Map();
export default function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'GET') return res.status(405).json({ error: { message: 'Méthode non autorisée' } });
  const o = req.headers.origin;
  if (o) { try { if (new URL(o).host !== req.headers.host) return res.status(403).json({ error: { message: 'Origine non autorisée' } }); } catch (e) { return res.status(403).json({}); } }
  const ip = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim() || 'x', now = Date.now();
  const a = (hits.get(ip) || []).filter(t => now - t < 60000); if (a.length >= 20) return res.status(429).json({ error: { message: 'Trop de requêtes' } }); a.push(now); hits.set(ip, a);
  const servers = [{ urls: ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302'] }];
  const urls = (process.env.TURN_URLS || '').split(',').map(s => s.trim()).filter(u => /^turns?:[a-z0-9.\-:?=_]+$/i.test(u));
  if (urls.length && process.env.TURN_USERNAME && process.env.TURN_CREDENTIAL) servers.push({ urls, username: process.env.TURN_USERNAME, credential: process.env.TURN_CREDENTIAL });
  return res.status(200).json({ iceServers: servers, relay: servers.length > 1 });
}
