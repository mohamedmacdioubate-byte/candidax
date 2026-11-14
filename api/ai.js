// Vercel Serverless Function — Relais sécurisé vers l'API du fournisseur IA choisi
// Emplacement : /api/ai.js → accessible automatiquement à l'URL /api/ai (zéro config Vercel)
//
// Supporte plusieurs fournisseurs : Anthropic (Claude) et OpenAI (GPT).
// Le fondateur choisit le fournisseur + la clé + le modèle depuis
// ⚙️ Paramètres → Configuration IA dans l'application.
//
// Body attendu (JSON) :
// {
//   provider: 'anthropic' | 'openai',
//   apiKey:   'sk-...'        (optionnel — sinon on utilise la variable d'env Vercel)
//   model:    'claude-sonnet-5' | 'gpt-4o-mini' | ... (texte libre)
//   system:   'instructions système...',
//   messages: [{role:'user', content:'...'}],
//   max_tokens: 1500
// }
//
// La réponse est toujours normalisée au format Anthropic :
// { content: [ { type:'text', text: '...' } ] }
// afin que le code front-end n'ait rien à changer selon le fournisseur.

async function callAnthropic({ apiKey, model, system, messages, max_tokens }) {
  const r = await fetch('https://api.anthropic.com/v1/messages', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'x-api-key': apiKey,
      'anthropic-version': '2023-06-01'
    },
    body: JSON.stringify({
      model: model || 'claude-sonnet-5',
      max_tokens: max_tokens || 1500,
      system: system || '',
      messages: messages || []
    })
  });
  const json = await r.json();
  if (json.error) {
    return { error: { message: json.error.message || 'Erreur Anthropic' } };
  }
  // Déjà au bon format : { content: [{type:'text', text:'...'}] }
  return json;
}

async function callOpenAI({ apiKey, model, system, messages, max_tokens }) {
  const oaMessages = [];
  if (system) oaMessages.push({ role: 'system', content: system });
  (messages || []).forEach((m) => oaMessages.push({ role: m.role, content: m.content }));

  const r = await fetch('https://api.openai.com/v1/chat/completions', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ' + apiKey
    },
    body: JSON.stringify({
      model: model || 'gpt-4o-mini',
      max_tokens: max_tokens || 1500,
      messages: oaMessages
    })
  });
  const json = await r.json();
  if (json.error) {
    return { error: { message: json.error.message || 'Erreur OpenAI' } };
  }
  const text = (json.choices && json.choices[0] && json.choices[0].message)
    ? json.choices[0].message.content
    : '';
  // Normalisation au format Anthropic pour que le front-end reste identique
  return { content: [{ type: 'text', text: text }] };
}

const PROVIDERS = {
  anthropic: { call: callAnthropic, envKey: 'ANTHROPIC_API_KEY' },
  openai: { call: callOpenAI, envKey: 'OPENAI_API_KEY' }
};

const SUPABASE_URL = process.env.SUPABASE_URL || 'https://pgepwkurvzptmcoxvpma.supabase.co';
// La clé anon est publique par conception (déjà dans app.html) ; elle sert uniquement à interroger Supabase.
const SUPABASE_ANON_KEY = process.env.SUPABASE_ANON_KEY || 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InBnZXB3a3VydnpwdG1jb3h2cG1hIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODc3NDUxMzUsImV4cCI6MjEwMzMyMTEzNX0.raTuycDw5XkjF7tW991tATH_at-kX8De7onFKyFcFuI';

const MODEL_RE = /^[A-Za-z0-9._:\-]{1,64}$/;
const MAX_BODY_CHARS = 60000;   // taille totale des messages + system
const MAX_MESSAGES = 30;
const MAX_TOKENS = 4000;
const RATE_MAX = 30;            // requêtes / minute / utilisateur (par instance)
const rate = new Map();

function allowedOrigin(req) {
  const o = req.headers.origin;
  if (!o) return null;
  const host = req.headers.host;
  try { if (new URL(o).host === host) return o; } catch (e) {}
  const extra = (process.env.ALLOWED_ORIGINS || '').split(',').map(s => s.trim()).filter(Boolean);
  return extra.indexOf(o) >= 0 ? o : null;
}

function rateLimited(uid) {
  const now = Date.now();
  const arr = (rate.get(uid) || []).filter(t => now - t < 60000);
  if (arr.length >= RATE_MAX) { rate.set(uid, arr); return true; }
  arr.push(now); rate.set(uid, arr);
  if (rate.size > 5000) { for (const k of rate.keys()) { if (!(rate.get(k) || []).length) rate.delete(k); } }
  return false;
}

async function verifyUser(token) {
  const r = await fetch(SUPABASE_URL + '/auth/v1/user', {
    headers: { apikey: SUPABASE_ANON_KEY, Authorization: 'Bearer ' + token }
  });
  if (!r.ok) return null;
  const u = await r.json();
  return u && u.id ? u : null;
}

async function isFounder(token, uid) {
  try {
    const r = await fetch(SUPABASE_URL + '/rest/v1/profiles?select=role&id=eq.' + encodeURIComponent(uid), {
      headers: { apikey: SUPABASE_ANON_KEY, Authorization: 'Bearer ' + token }
    });
    const j = await r.json();
    return Array.isArray(j) && j[0] && j[0].role === 'founder';
  } catch (e) { return false; }
}

export default async function handler(req, res) {
  // CORS : uniquement la même origine (ou ALLOWED_ORIGINS)
  const origin = allowedOrigin(req);
  if (origin) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
  }
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Cache-Control', 'no-store');

  if (req.method === 'OPTIONS') return res.status(origin ? 204 : 403).end();
  if (req.method !== 'POST') {
    return res.status(405).json({ error: { message: 'Méthode non autorisée' } });
  }
  if (req.headers.origin && !origin) {
    return res.status(403).json({ error: { message: 'Origine non autorisée' } });
  }

  // Authentification obligatoire : jeton de session Supabase
  const auth = req.headers.authorization || '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
  if (!token) return res.status(401).json({ error: { message: 'Connexion requise' } });
  let user = null;
  try { user = await verifyUser(token); } catch (e) {}
  if (!user) return res.status(401).json({ error: { message: 'Session invalide ou expirée' } });
  if (rateLimited(user.id)) {
    return res.status(429).json({ error: { message: 'Trop de requêtes, réessayez dans une minute.' } });
  }

  let body = req.body;
  if (typeof body === 'string') {
    try { body = JSON.parse(body); }
    catch (e) { return res.status(400).json({ error: { message: 'Corps de requête invalide' } }); }
  }
  body = body && typeof body === 'object' ? body : {};

  const providerKey = String(body.provider || 'anthropic').toLowerCase();
  const provider = Object.prototype.hasOwnProperty.call(PROVIDERS, providerKey) ? PROVIDERS[providerKey] : null;
  if (!provider) {
    return res.status(400).json({ error: { message: 'Fournisseur IA inconnu' } });
  }

  // Validation des entrées
  const model = body.model == null || body.model === '' ? undefined : String(body.model);
  if (model !== undefined && !MODEL_RE.test(model)) {
    return res.status(400).json({ error: { message: 'Nom de modèle invalide' } });
  }
  const msgs = Array.isArray(body.messages) ? body.messages : null;
  if (!msgs || !msgs.length || msgs.length > MAX_MESSAGES) {
    return res.status(400).json({ error: { message: 'Messages invalides' } });
  }
  let total = typeof body.system === 'string' ? body.system.length : 0;
  const clean = [];
  for (const m of msgs) {
    if (!m || (m.role !== 'user' && m.role !== 'assistant') || typeof m.content !== 'string') {
      return res.status(400).json({ error: { message: 'Message invalide' } });
    }
    total += m.content.length;
    clean.push({ role: m.role, content: m.content });
  }
  if (total > MAX_BODY_CHARS) {
    return res.status(413).json({ error: { message: 'Requête trop volumineuse' } });
  }
  const system = typeof body.system === 'string' ? body.system : '';
  const max_tokens = Math.min(Math.max(parseInt(body.max_tokens, 10) || 1500, 1), MAX_TOKENS);

  // Clé : celle de l'environnement Vercel ; une clé fournie dans la requête
  // n'est acceptée que du fondateur (test de connexion depuis ses paramètres).
  let apiKey = process.env[provider.envKey];
  if (body.apiKey && typeof body.apiKey === 'string' && body.apiKey.length < 300) {
    if (await isFounder(token, user.id)) apiKey = body.apiKey;
  }
  if (!apiKey) {
    return res.status(500).json({
      error: { message: 'Clé API ' + providerKey + ' non configurée (variable Vercel ' + provider.envKey + ' ou clé du fondateur dans Paramètres).' }
    });
  }

  try {
    const result = await provider.call({ apiKey, model, system, messages: clean, max_tokens });
    return res.status(200).json(result);
  } catch (err) {
    return res.status(502).json({ error: { message: 'Erreur du fournisseur IA' } });
  }
}
