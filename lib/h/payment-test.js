// Vercel Serverless — test des intégrations de paiement (fondateur uniquement, vérifié par la base avec le jeton de l'utilisateur).
// POST /api/payment-test  → { stripe:{...}, paypal:{...} } : présence des variables, accès à l'API du prestataire, mode test/live.
// Ne renvoie JAMAIS une clé : uniquement des booléens et des messages.
import { sameOrigin, STRIPE_API } from '../../api/_stripe.js';
import { isFounderSession } from '../../api/_founder.js';
import { PP_BASE, ppConfigured } from '../../api/_paypal.js';

const rate = new Map();
function limited(k) { const n = Date.now(), a = (rate.get(k) || []).filter(t => n - t < 60000); if (a.length >= 6) { rate.set(k, a); return true; } a.push(n); rate.set(k, a); return false; }
async function timed(url, init) { const c = new AbortController(); const t = setTimeout(() => c.abort(), 8000); try { return await fetch(url, Object.assign({ signal: c.signal }, init)); } finally { clearTimeout(t); } }

async function testStripe() {
  const key = process.env.STRIPE_SECRET_KEY || '';
  const out = { keys: !!key, webhook_secret: !!process.env.STRIPE_WEBHOOK_SECRET, prices: !!(process.env.STRIPE_PRICE_STARTER && process.env.STRIPE_PRICE_PRO), mode: key ? (key.startsWith('sk_live') || key.startsWith('rk_live') ? 'live' : 'test') : null, api: false, message: '' };
  if (!key) { out.message = 'STRIPE_SECRET_KEY absente dans Vercel.'; return out; }
  try { const r = await timed(STRIPE_API + '/v1/balance', { headers: { Authorization: 'Bearer ' + key } }); out.api = r.ok; out.message = r.ok ? 'Connexion à Stripe réussie.' : 'Stripe a refusé la clé (code ' + r.status + ').'; }
  catch (e) { out.message = 'Stripe injoignable.'; }
  if (out.api && !out.webhook_secret) out.message += ' ⚠️ STRIPE_WEBHOOK_SECRET manquante : les paiements ne seront pas confirmés automatiquement.';
  return out;
}
async function testPaypal() {
  const out = { keys: ppConfigured(), webhook_id: !!process.env.PAYPAL_WEBHOOK_ID, plans: !!(process.env.PAYPAL_PLAN_STARTER && process.env.PAYPAL_PLAN_PRO), mode: /sandbox/.test(PP_BASE) ? 'sandbox' : 'live', api: false, message: '' };
  if (!out.keys) { out.message = 'PAYPAL_CLIENT_ID / PAYPAL_CLIENT_SECRET absents dans Vercel.'; return out; }
  try {
    const r = await timed(PP_BASE + '/v1/oauth2/token', { method: 'POST', headers: { Authorization: 'Basic ' + Buffer.from(process.env.PAYPAL_CLIENT_ID + ':' + process.env.PAYPAL_CLIENT_SECRET).toString('base64'), 'Content-Type': 'application/x-www-form-urlencoded' }, body: 'grant_type=client_credentials' });
    out.api = r.ok; out.message = r.ok ? 'Connexion à PayPal réussie.' : 'PayPal a refusé les identifiants (code ' + r.status + ').';
  } catch (e) { out.message = 'PayPal injoignable.'; }
  if (out.api && !out.webhook_id) out.message += ' ⚠️ PAYPAL_WEBHOOK_ID manquant : les paiements ne seront pas confirmés automatiquement.';
  return out;
}

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ error: { message: 'Méthode non autorisée' } });
  if (!sameOrigin(req)) return res.status(403).json({ error: { message: 'Origine non autorisée' } });
  const m = /^Bearer (.+)$/.exec(req.headers.authorization || '');
  const token = m ? m[1] : null;
  if (!(await isFounderSession(token))) return res.status(403).json({ error: { message: 'Réservé au fondateur' } });
  if (limited(token.slice(-24))) return res.status(429).json({ error: { message: 'Trop de tests, réessayez dans une minute.' } });
  const [stripe, paypal] = await Promise.all([testStripe(), testPaypal()]);
  return res.status(200).json({ stripe, paypal, tested_at: new Date().toISOString() });
}
