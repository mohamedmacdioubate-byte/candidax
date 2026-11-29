// Vercel Serverless — crée un abonnement PayPal (l'entreprise l'approuve sur paypal.com)
// POST /api/paypal-checkout   body : { plan: 'starter' | 'pro' }   → { url }
// L'essai gratuit se règle dans le plan PayPal (cycle d'essai) — voir README.
import { sameOrigin, authEntreprise, siteUrl, sbUser } from './_stripe.js';
import { pp, ppConfigured, planIdFor } from './_paypal.js';

const rate = new Map();
function limited(uid) { const n = Date.now(), a = (rate.get(uid) || []).filter(t => n - t < 60000); if (a.length >= 6) { rate.set(uid, a); return true; } a.push(n); rate.set(uid, a); return false; }

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ error: { message: 'Méthode non autorisée' } });
  if (!sameOrigin(req)) return res.status(403).json({ error: { message: 'Origine non autorisée' } });
  if (!ppConfigured()) return res.status(500).json({ error: { message: 'PayPal non configuré : ajoutez PAYPAL_CLIENT_ID et PAYPAL_CLIENT_SECRET dans Vercel.' } });
  const a = await authEntreprise(req).catch(() => null);
  if (!a) return res.status(401).json({ error: { message: 'Session invalide ou expirée' } });
  if (a.role !== 'entreprise' || !a.org) return res.status(403).json({ error: { message: 'Réservé aux comptes entreprise' } });
  // Interrupteur du fondateur (script 30) : si ce moyen de paiement est désactivé, aucune session n'est créée. Anciennes bases : on laisse passer.
  const _en = await sbUser('/rest/v1/rpc/payment_method_allowed', a.token, { method: 'POST', body: JSON.stringify({ p_id: 'paypal', p_plan: (typeof (req.body && req.body.plan) === 'string' && /^[a-z0-9_-]{2,30}$/.test(req.body.plan)) ? req.body.plan : null }) }).catch(() => true);
  if (_en === false) return res.status(403).json({ error: { message: 'Le paiement PayPal est indisponible pour votre pays, votre devise ou momentanément désactivé. Choisissez un autre moyen de paiement.' } });
  if (limited(a.user.id)) return res.status(429).json({ error: { message: 'Trop de tentatives, réessayez dans une minute.' } });
  let body = req.body; if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
  const plan = body && typeof body.plan === 'string' && /^[a-z0-9_-]{2,30}$/.test(body.plan) ? body.plan : null;
  if (!plan) return res.status(400).json({ error: { message: 'Forfait invalide' } });
  const ids = await sbUser('/rest/v1/rpc/plan_payment_ids', a.token, { method: 'POST', body: JSON.stringify({ p_plan: plan }) }).catch(() => null);
  const planId = (ids && ids.paypal_plan_id) || planIdFor(plan);
  if (!planId) return res.status(400).json({ error: { message: 'Plan PayPal non configuré pour ce forfait.' } });
  try {
    const site = siteUrl(req);
    const s = await pp('POST', '/v1/billing/subscriptions', {
      plan_id: planId, custom_id: a.org.slice(0, 127), subscriber: { email_address: a.user.email },
      application_context: { brand_name: 'CANDIDAX', user_action: 'SUBSCRIBE_NOW', shipping_preference: 'NO_SHIPPING',
        return_url: site + '/app.html?paid=1', cancel_url: site + '/app.html?paid=0' }
    });
    const link = (s.links || []).find(l => l.rel === 'approve');
    if (!link) throw new Error('lien manquant');
    return res.status(200).json({ url: link.href });
  } catch (e) {
    return res.status(502).json({ error: { message: 'Impossible de créer le paiement PayPal. Réessayez.' } });
  }
}
