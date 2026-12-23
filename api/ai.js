// Vercel Serverless Function — Relais sécurisé vers l'API du fournisseur IA choisi
// Emplacement : /api/ai.js → accessible automatiquement à l'URL /api/ai (zéro config Vercel)
//
// Par défaut (provider « hub ») : AI Hub gratuit — Gemini, Groq, Mistral, OpenRouter (:free), Ollama — avec bascule
// automatique et plafonds gratuits (voir _hub.js, administré par le fondateur dans « 🧠 AI Hub »).
// Fournisseurs payants directs (anthropic, openai) : réservés au fondateur, avec SA clé fournie explicitement
// dans la requête ; jamais de clé d'environnement, donc aucune dépense automatique.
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
  return { content: [{ type: 'text', text: text }], usage: json.usage, model: json.model };
}

const PROVIDERS = {
  anthropic: { call: callAnthropic, envKey: 'ANTHROPIC_API_KEY' },
  openai: { call: callOpenAI, envKey: 'OPENAI_API_KEY' }
};

import { complete as hubComplete } from './_hub.js';
import { isFounderSession } from './_founder.js';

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

const cvRate = new Map();
function cvRateLimited(uid) {   // 20 extractions de CV / heure / utilisateur (par instance)
  const now = Date.now(), arr = (cvRate.get(uid) || []).filter(t => now - t < 3600000);
  if (arr.length >= 20) { cvRate.set(uid, arr); return true; }
  arr.push(now); cvRate.set(uid, arr); return false;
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

async function getProfile(token, uid) {
  try {
    const r = await fetch(SUPABASE_URL + '/rest/v1/profiles?select=role,is_founder&id=eq.' + encodeURIComponent(uid), {
      headers: { apikey: SUPABASE_ANON_KEY, Authorization: 'Bearer ' + token }
    });
    const j = await r.json();
    return Array.isArray(j) && j[0] ? j[0] : null;
  } catch (e) { return null; }
}
const isFounderProfile = p => !!p && (p.is_founder === true || p.role === 'founder');

// Fonctionnalités IA reconnues. cvParsing = extraction du CV à la candidature (hors forfait, réglage global).
const AI_FEATURES = ['aiSuggestions', 'aiAnalysis', 'aiChatbot', 'askCandidax', 'aiInterviewQuestions'];

// Droits et quota IA vérifiés par la base (Supabase) avec le jeton de l'utilisateur : impossible à contourner côté navigateur
async function checkEntitlement(token, feature) {
  const r = await fetch(SUPABASE_URL + '/rest/v1/rpc/use_ai', {
    method: 'POST',
    headers: { apikey: SUPABASE_ANON_KEY, Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' },
    body: JSON.stringify({ p_feature: feature })
  });
  if (r.ok) return { ok: true };
  const t = await r.text();
  if (/feature_locked/.test(t)) return { ok: false, status: 403, message: 'Cette fonctionnalité n\'est pas incluse dans votre forfait.' };
  if (/quota_exceeded/.test(t)) return { ok: false, status: 429, message: 'Votre quota mensuel d\'utilisation de l\'IA est atteint. Passez à un forfait supérieur ou contactez-nous.' };
  return { ok: false, status: 500, message: 'Vérification des droits impossible. Réessayez.' };
}

// Journal de consommation (jetons uniquement, jamais le contenu) — nécessite SUPABASE_SERVICE_ROLE_KEY
async function logUsage(userId, feature, providerKey, model, result) {
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!key) return;
  const u = (result && result.usage) || {};
  const inTok = u.input_tokens != null ? u.input_tokens : (u.prompt_tokens || 0);
  const outTok = u.output_tokens != null ? u.output_tokens : (u.completion_tokens || 0);
  try {
    await fetch(SUPABASE_URL + '/rest/v1/rpc/log_ai_usage', {
      method: 'POST',
      headers: Object.assign({ apikey: key, 'Content-Type': 'application/json' }, key.startsWith('sb_') ? {} : { Authorization: 'Bearer ' + key }),
      body: JSON.stringify({ p_user: userId, p_feature: feature || 'unknown', p_provider: providerKey, p_model: (result && result.model) || model || '', p_in: inTok, p_out: outTok })
    });
  } catch (e) {}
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

  const providerKey = String(body.provider || 'hub').toLowerCase();
  const useHub = providerKey === 'hub' || providerKey === 'auto';
  const provider = !useHub && Object.prototype.hasOwnProperty.call(PROVIDERS, providerKey) ? PROVIDERS[providerKey] : null;
  if (!useHub && !provider) {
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
  const cvOnly = body.feature === 'cvParsing';
  const max_tokens = Math.min(Math.max(parseInt(body.max_tokens, 10) || 1500, 1), cvOnly ? 800 : MAX_TOKENS);

  // Clé : celle de l'environnement Vercel ; une clé fournie dans la requête
  // n'est acceptée que du fondateur (test de connexion depuis ses paramètres).
  const profile = await getProfile(token, user.id);
  const founder = isFounderProfile(profile) && (await isFounderSession(token));   // exemption réservée à une vraie session fondateur (MFA incluse)
  let apiKey = '';
  if (!useHub) {
    // Fournisseur payant direct : fondateur seulement, avec sa clé explicite (jamais la variable d'environnement)
    if (!founder) return res.status(403).json({ error: { message: 'Fournisseur payant non autorisé : l\'IA passe par le Hub gratuit.' } });
    if (typeof body.apiKey !== 'string' || !body.apiKey || body.apiKey.length > 300) return res.status(400).json({ error: { message: 'Clé du fondateur requise pour ce fournisseur payant.' } });
    apiKey = body.apiKey;
  }

  // Contrôle d'accès côté serveur (forfait + quota). Le fondateur est exempté.
  const feature = typeof body.feature === 'string' ? body.feature : '';
  if (!founder) {
    if (feature === 'cvParsing') {
      // Extraction du CV (hors forfait) : volontairement bridée pour ne pas servir d'IA gratuite
      if (total > 9000 || cvRateLimited(user.id)) return res.status(429).json({ error: { message: 'Limite d\'extraction de CV atteinte, réessayez plus tard.' } });
    }
    else if (profile && profile.role === 'entreprise' && AI_FEATURES.indexOf(feature) >= 0) {
      const c = await checkEntitlement(token, feature);
      if (!c.ok) return res.status(c.status).json({ error: { message: c.message } });
    } else {
      return res.status(403).json({ error: { message: 'Utilisation de l\'IA non autorisée pour ce compte ou cette fonction.' } });
    }
  }

  if (useHub) {
    try {
      const r = await hubComplete({ system, messages: clean, max_tokens });
      const out = { content: [{ type: 'text', text: r.text }], usage: { input_tokens: r.tin, output_tokens: r.tout }, model: r.model };
      await logUsage(user.id, feature || (founder ? 'founder' : ''), r.provider, r.model, out);
      if (founder) out.provider = r.provider;
      return res.status(200).json(out);
    } catch (e) {
      const msg = 'Les assistants IA gratuits sont momentanément indisponibles (quota atteint ou panne). Réessayez plus tard.';
      return res.status(503).json({ error: { message: founder && e.details && e.details.length ? msg + ' — ' + e.details.join(' · ') : msg } });
    }
  }
  try {
    const result = await provider.call({ apiKey, model, system, messages: clean, max_tokens });
    if (!result || !result.error) await logUsage(user.id, feature || (founder ? 'founder' : ''), providerKey, model, result);
    return res.status(200).json(result);
  } catch (err) {
    return res.status(502).json({ error: { message: 'Erreur du fournisseur IA' } });
  }
}
