// Vercel Serverless — reçoit les événements Stripe et met à jour l'abonnement CÔTÉ SERVEUR.
// URL à déclarer dans Stripe : https://VOTRE-SITE/api/stripe-webhook
// Événements : checkout.session.completed, customer.subscription.created/updated/deleted
// Variables Vercel : STRIPE_SECRET_KEY, STRIPE_WEBHOOK_SECRET, SUPABASE_SERVICE_ROLE_KEY, STRIPE_PRICE_STARTER, STRIPE_PRICE_PRO
import crypto from 'node:crypto';
import { stripe, sbService } from './_stripe.js';

export const config = { api: { bodyParser: false } };

function raw(req) {
  return new Promise((resolve, reject) => {
    const chunks = []; let n = 0;
    req.on('data', c => { n += c.length; if (n > 1e6) { reject(new Error('trop gros')); req.destroy(); } else chunks.push(c); });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

export function verifySignature(buf, header, secret, tolerance = 300, now = Date.now()) {
  if (!header || !secret) return false;
  const parts = {}; String(header).split(',').forEach(kv => { const i = kv.indexOf('='); if (i > 0) (parts[kv.slice(0, i).trim()] = parts[kv.slice(0, i).trim()] || []).push(kv.slice(i + 1).trim()); });
  const t = parseInt((parts.t || [])[0], 10);
  if (!t || Math.abs(now / 1000 - t) > tolerance) return false;
  const expected = crypto.createHmac('sha256', secret).update(t + '.' + buf.toString('utf8')).digest('hex');
  return (parts.v1 || []).some(sig => {
    try { const a = Buffer.from(sig, 'hex'), b = Buffer.from(expected, 'hex'); return a.length === b.length && crypto.timingSafeEqual(a, b); } catch (e) { return false; }
  });
}

async function planFromSub(sub) {
  const m = sub.metadata && sub.metadata.plan;
  if (m && /^[a-z0-9_-]{2,30}$/.test(m)) return m;   // le plan est validé par la base (clé étrangère)
  const items = (sub.items && sub.items.data) || [];
  const id = items[0] && items[0].price && items[0].price.id;
  if (id && id === process.env.STRIPE_PRICE_PRO) return 'pro';
  if (id && id === process.env.STRIPE_PRICE_STARTER) return 'starter';
  if (id) { try { return (await sbService('plan_for_stripe_price', { p_id: id })) || null; } catch (e) {} }
  return null;
}

export async function syncSubscription(subId) {
  const sub = await stripe('GET', '/v1/subscriptions/' + encodeURIComponent(subId));   // source de vérité : on relit chez Stripe
  const customer = typeof sub.customer === 'string' ? sub.customer : sub.customer && sub.customer.id;
  let org = sub.metadata && sub.metadata.org;
  if (!org && customer) org = await sbService('stripe_org_for_customer', { p_customer: customer });
  const plan = await planFromSub(sub);
  if (!org || !plan) return { skipped: true };
  const st = sub.status;
  if (st === 'incomplete') return { skipped: true };
  const status = st === 'trialing' ? 'trial' : (st === 'active' || st === 'past_due') ? 'active' : 'revoked';
  const item = ((sub.items && sub.items.data) || [])[0] || {};
  const endTs = sub.current_period_end || item.current_period_end || sub.trial_end;
  const expires = status === 'revoked' ? new Date() : new Date((endTs || (Date.now() / 1000 + 86400)) * 1000);
  const trialDays = sub.trial_start && sub.trial_end ? Math.round((sub.trial_end - sub.trial_start) / 86400) : null;
  await sbService('stripe_apply_subscription', {
    p_org: org, p_plan: plan, p_status: status, p_expires: expires.toISOString(),
    p_customer: customer, p_subscription: sub.id, p_stripe_status: st,
    p_cancel: !!(sub.cancel_at_period_end || sub.cancel_at), p_trial_days: trialDays
  });
  return { ok: true, org, plan, status };
}

export default async function handler(req, res) {
  if (req.method !== 'POST') return res.status(405).end();
  const secret = process.env.STRIPE_WEBHOOK_SECRET;
  if (!secret || !process.env.STRIPE_SECRET_KEY) return res.status(500).json({ error: 'Stripe non configuré' });
  let buf;
  try { buf = await raw(req); } catch (e) { return res.status(400).json({ error: 'Corps invalide' }); }
  if (!verifySignature(buf, req.headers['stripe-signature'], secret)) return res.status(400).json({ error: 'Signature invalide' });
  let ev; try { ev = JSON.parse(buf.toString('utf8')); } catch (e) { return res.status(400).json({ error: 'JSON invalide' }); }
  try {
    const o = ev.data && ev.data.object || {};
    if (ev.type === 'checkout.session.completed' && o.mode === 'subscription' && o.subscription) {
      await syncSubscription(typeof o.subscription === 'string' ? o.subscription : o.subscription.id);
    } else if (/^customer\.subscription\.(created|updated|deleted)$/.test(ev.type) && o.id) {
      await syncSubscription(o.id);
    }
    return res.status(200).json({ received: true });
  } catch (e) {
    return res.status(500).json({ error: 'Traitement échoué, Stripe réessaiera.' });   // 5xx → Stripe renvoie l'événement
  }
}
