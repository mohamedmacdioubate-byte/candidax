// Vercel Serverless — reçoit les événements PayPal et met à jour l'abonnement CÔTÉ SERVEUR.
// URL à déclarer dans PayPal : https://VOTRE-SITE/api/paypal-webhook
// Événements : BILLING.SUBSCRIPTION.ACTIVATED / UPDATED / CANCELLED / SUSPENDED / EXPIRED / PAYMENT.FAILED, PAYMENT.SALE.COMPLETED
import { sbService } from './_stripe.js';
import { pp, ppConfigured, planForId } from './_paypal.js';

export const config = { api: { bodyParser: false } };
function raw(req) {
  return new Promise((resolve, reject) => {
    const c = []; let n = 0;
    req.on('data', d => { n += d.length; if (n > 1e6) { reject(new Error('trop gros')); req.destroy(); } else c.push(d); });
    req.on('end', () => resolve(Buffer.concat(c))); req.on('error', reject);
  });
}

// PayPal vérifie lui-même la signature : on lui renvoie les en-têtes reçus
async function verified(h, event) {
  if (!process.env.PAYPAL_WEBHOOK_ID) return false;
  const r = await pp('POST', '/v1/notifications/verify-webhook-signature', {
    auth_algo: h['paypal-auth-algo'], cert_url: h['paypal-cert-url'], transmission_id: h['paypal-transmission-id'],
    transmission_sig: h['paypal-transmission-sig'], transmission_time: h['paypal-transmission-time'],
    webhook_id: process.env.PAYPAL_WEBHOOK_ID, webhook_event: event
  });
  return r.verification_status === 'SUCCESS';
}

export async function syncPaypal(subId) {
  const s = await pp('GET', '/v1/billing/subscriptions/' + encodeURIComponent(subId));   // source de vérité
  const org = String(s.custom_id || '').toLowerCase(); let plan = planForId(s.plan_id);
  if (!plan) { try { plan = (await sbService('plan_for_paypal', { p_id: s.plan_id })) || null; } catch (e) {} }
  if (!org || !plan) return { skipped: true };
  const bi = s.billing_info || {};
  const trialLeft = (bi.cycle_executions || []).some(c => c.tenure_type === 'TRIAL' && (c.cycles_remaining || 0) > 0);
  const next = bi.next_billing_time ? new Date(bi.next_billing_time) : null;
  const lastPay = bi.last_payment && bi.last_payment.time ? new Date(bi.last_payment.time) : null;
  let status, expires;
  if (s.status === 'ACTIVE') { status = trialLeft ? 'trial' : 'active'; expires = next || new Date(Date.now() + 30 * 86400000); }
  else if (s.status === 'CANCELLED' && (lastPay || next) && new Date((next || lastPay).getTime() + (next ? 0 : 30 * 86400000)) > new Date()) {
    status = trialLeft ? 'trial' : 'active'; expires = next || new Date(lastPay.getTime() + 30 * 86400000);   // payé jusqu'à la fin de la période
  }
  else if (s.status === 'APPROVAL_PENDING' || s.status === 'APPROVED') return { skipped: true };
  else { status = 'revoked'; expires = new Date(); }
  await sbService('paypal_apply_subscription', {
    p_org: org, p_plan: plan, p_status: status, p_expires: expires.toISOString(), p_paypal_sub: s.id,
    p_paypal_status: s.status, p_cancel: s.status === 'CANCELLED', p_trial_days: null
  });
  return { ok: true, org, plan, status };
}

export default async function handler(req, res) {
  if (req.method !== 'POST') return res.status(405).end();
  if (!ppConfigured() || !process.env.PAYPAL_WEBHOOK_ID) return res.status(500).json({ error: 'PayPal non configuré' });
  let buf; try { buf = await raw(req); } catch (e) { return res.status(400).json({ error: 'Corps invalide' }); }
  let ev; try { ev = JSON.parse(buf.toString('utf8')); } catch (e) { return res.status(400).json({ error: 'JSON invalide' }); }
  try {
    if (!(await verified(req.headers, ev))) return res.status(400).json({ error: 'Signature invalide' });
    const t = String(ev.event_type || ''); const r = ev.resource || {};
    let id = null;
    if (/^BILLING\.SUBSCRIPTION\./.test(t)) id = r.id;
    else if (t === 'PAYMENT.SALE.COMPLETED') id = r.billing_agreement_id;
    if (id) await syncPaypal(id);
    return res.status(200).json({ received: true });
  } catch (e) {
    return res.status(500).json({ error: 'Traitement échoué, PayPal réessaiera.' });
  }
}
