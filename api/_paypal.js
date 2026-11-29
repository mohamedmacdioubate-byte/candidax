// Utilitaires PayPal (API Subscriptions), sans dépendance.
// Variables Vercel : PAYPAL_CLIENT_ID, PAYPAL_CLIENT_SECRET, PAYPAL_WEBHOOK_ID, PAYPAL_PLAN_STARTER, PAYPAL_PLAN_PRO
// PAYPAL_ENV=sandbox pour les tests (par défaut : production)
export const PP_BASE = process.env.PAYPAL_API_BASE || (process.env.PAYPAL_ENV === 'sandbox' ? 'https://api-m.sandbox.paypal.com' : 'https://api-m.paypal.com');

export function ppConfigured() { return !!(process.env.PAYPAL_CLIENT_ID && process.env.PAYPAL_CLIENT_SECRET); }

let cached = { token: '', exp: 0 };
export async function ppToken() {
  if (cached.token && Date.now() < cached.exp) return cached.token;
  const basic = Buffer.from(process.env.PAYPAL_CLIENT_ID + ':' + process.env.PAYPAL_CLIENT_SECRET).toString('base64');
  const r = await fetch(PP_BASE + '/v1/oauth2/token', {
    method: 'POST', headers: { Authorization: 'Basic ' + basic, 'Content-Type': 'application/x-www-form-urlencoded' },
    body: 'grant_type=client_credentials'
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || !j.access_token) throw new Error('Authentification PayPal refusée');
  cached = { token: j.access_token, exp: Date.now() + Math.max(60, (j.expires_in || 300) - 60) * 1000 };
  return cached.token;
}

export async function pp(method, path, body) {
  const t = await ppToken();
  const r = await fetch(PP_BASE + path, {
    method, headers: { Authorization: 'Bearer ' + t, 'Content-Type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined
  });
  const txt = await r.text(); let j = {}; try { j = txt ? JSON.parse(txt) : {}; } catch (e) {}
  if (!r.ok) { const e = new Error((j && (j.message || j.name)) || 'Erreur PayPal'); e.status = r.status; throw e; }
  return j;
}

export function planIdFor(plan) { return plan === 'starter' ? process.env.PAYPAL_PLAN_STARTER : plan === 'pro' ? process.env.PAYPAL_PLAN_PRO : null; }
export function planForId(id) {
  if (id && id === process.env.PAYPAL_PLAN_PRO) return 'pro';
  if (id && id === process.env.PAYPAL_PLAN_STARTER) return 'starter';
  return null;
}
