// Vercel Serverless Function — Talent Sourcing par recherche web (SerpAPI)
// URL : /api/source  — nécessite la variable d'environnement Vercel SERPAPI_KEY
// Réservé aux comptes entreprise (et fondateur) connectés. La clé reste côté serveur.
//
// Body JSON : { keywords: 'développeur react', location: 'Conakry', site: 'linkedin' | 'github' | 'behance' | 'malt' | 'web' }
// Réponse   : { results: [{ title, link, snippet, source }] }

import { isFounderSession } from '../../api/_founder.js';

const SUPABASE_URL = process.env.SUPABASE_URL || 'https://pgepwkurvzptmcoxvpma.supabase.co';
const SUPABASE_ANON_KEY = process.env.SUPABASE_ANON_KEY || 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InBnZXB3a3VydnpwdG1jb3h2cG1hIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODc3NDUxMzUsImV4cCI6MjEwMzMyMTEzNX0.raTuycDw5XkjF7tW991tATH_at-kX8De7onFKyFcFuI';

const SITES = {
  linkedin: 'site:linkedin.com/in',
  github: 'site:github.com',
  behance: 'site:behance.net',
  malt: 'site:malt.fr/profile',
  web: ''
};
const RATE_MAX = 10; // recherches / minute / utilisateur (par instance)
const rate = new Map();

function limited(uid) {
  const now = Date.now();
  const arr = (rate.get(uid) || []).filter(t => now - t < 60000);
  if (arr.length >= RATE_MAX) { rate.set(uid, arr); return true; }
  arr.push(now); rate.set(uid, arr);
  return false;
}
function clean(s, max) {
  return String(s == null ? '' : s).replace(/["\\<>{}|^`]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, max);
}
function sameOrigin(req) {
  const o = req.headers.origin;
  if (!o) return true;
  try { if (new URL(o).host === req.headers.host) return true; } catch (e) {}
  return (process.env.ALLOWED_ORIGINS || '').split(',').map(s => s.trim()).filter(Boolean).indexOf(o) >= 0;
}
async function sb(path, token) {
  const r = await fetch(SUPABASE_URL + path, { headers: { apikey: SUPABASE_ANON_KEY, Authorization: 'Bearer ' + token } });
  return r.ok ? r.json() : null;
}

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ error: { message: 'Méthode non autorisée' } });
  if (!sameOrigin(req)) return res.status(403).json({ error: { message: 'Origine non autorisée' } });

  const auth = req.headers.authorization || '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
  if (!token) return res.status(401).json({ error: { message: 'Connexion requise' } });
  let user = null;
  try { user = await sb('/auth/v1/user', token); } catch (e) {}
  if (!user || !user.id) return res.status(401).json({ error: { message: 'Session invalide ou expirée' } });

  let prof = null;
  try { prof = await sb('/rest/v1/profiles?select=role,is_founder&id=eq.' + encodeURIComponent(user.id), token); } catch (e) {}
  const p = Array.isArray(prof) && prof[0];
  const isF = !!(p && p.is_founder) && (await isFounderSession(token));
  if (!p || (p.role !== 'entreprise' && !isF)) {
    return res.status(403).json({ error: { message: 'Réservé aux comptes entreprise' } });
  }
  // Droit du forfait vérifié côté serveur (le fondateur est exempté) : évite de consommer la clé SerpAPI sans abonnement
  if (!isF) {
    let ok = false;
    try {
      const r = await fetch(SUPABASE_URL + '/rest/v1/rpc/has_feature', {
        method: 'POST', headers: { apikey: SUPABASE_ANON_KEY, Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' },
        body: JSON.stringify({ p_key: 'talentPool' })
      });
      ok = r.ok && (await r.json()) === true;
    } catch (e) {}
    if (!ok) return res.status(403).json({ error: { message: 'Le sourcing n\'est pas inclus dans votre forfait ou votre abonnement est inactif.' } });
  }
  if (limited(user.id)) return res.status(429).json({ error: { message: 'Trop de recherches, réessayez dans une minute.' } });

  const key = process.env.SERPAPI_KEY;
  if (!key) return res.status(500).json({ error: { message: 'Sourcing non configuré : ajoutez SERPAPI_KEY dans les variables Vercel.' } });

  let body = req.body;
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
  body = body && typeof body === 'object' ? body : {};
  const keywords = clean(body.keywords, 100);
  if (keywords.length < 2) return res.status(400).json({ error: { message: 'Entrez au moins un mot-clé' } });
  const location = clean(body.location, 60);
  const site = Object.prototype.hasOwnProperty.call(SITES, body.site) ? body.site : 'web';
  const q = [SITES[site], keywords, location].filter(Boolean).join(' ');

  try {
    const url = 'https://serpapi.com/search.json?engine=google&num=10&hl=fr&q=' + encodeURIComponent(q) + '&api_key=' + encodeURIComponent(key);
    const r = await fetch(url);
    const j = await r.json();
    if (j.error) return res.status(502).json({ error: { message: 'Le service de recherche a refusé la requête' } });
    const results = (j.organic_results || []).slice(0, 10).map(x => ({
      title: String(x.title || '').slice(0, 200),
      link: /^https:\/\//.test(x.link || '') ? String(x.link).slice(0, 500) : '',
      snippet: String(x.snippet || '').slice(0, 400),
      source: site
    })).filter(x => x.link);
    return res.status(200).json({ results });
  } catch (e) {
    return res.status(502).json({ error: { message: 'Service de recherche indisponible' } });
  }
}
