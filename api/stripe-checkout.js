// Vercel Serverless — crée une session de paiement Stripe Checkout (abonnement avec essai gratuit)
// POST /api/stripe-checkout   body : { plan: 'starter' | 'pro' }   → { url }
// Variables Vercel : STRIPE_SECRET_KEY, STRIPE_PRICE_STARTER, STRIPE_PRICE_PRO (optionnel : STRIPE_TRIAL_DAYS, SITE_URL)
import { sameOrigin, stripe, authEntreprise, sbUser, siteUrl } from './_stripe.js';

const rate = new Map();
function limited(uid) {
  const now = Date.now(); const a = (rate.get(uid) || []).filter(t => now - t < 60000);
  if (a.length >= 6) { rate.set(uid, a); return true; } a.push(now); rate.set(uid, a); return false;
}

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ error: { message: 'Méthode non autorisée' } });
  if (!sameOrigin(req)) return res.status(403).json({ error: { message: 'Origine non autorisée' } });
  if (!process.env.STRIPE_SECRET_KEY) return res.status(500).json({ error: { message: 'Paiement par carte non configuré : ajoutez STRIPE_SECRET_KEY dans Vercel.' } });

  const a = await authEntreprise(req).catch(() => null);
  if (!a) return res.status(401).json({ error: { message: 'Session invalide ou expirée' } });
  if (a.role !== 'entreprise' || !a.org) return res.status(403).json({ error: { message: 'Réservé aux comptes entreprise' } });
  // Interrupteur du fondateur (script 30) : si ce moyen de paiement est désactivé, aucune session n'est créée. Anciennes bases : on laisse passer.
  const _en = await sbUser('/rest/v1/rpc/payment_method_allowed', a.token, { method: 'POST', body: JSON.stringify({ p_id: 'stripe', p_plan: (typeof (req.body && req.body.plan) === 'string' && /^[a-z0-9_-]{2,30}$/.test(req.body.plan)) ? req.body.plan : null }) }).catch(() => true);
  if (_en === false) return res.status(403).json({ error: { message: 'Le paiement par carte est indisponible pour votre pays, votre devise ou momentanément désactivé. Choisissez un autre moyen de paiement.' } });
  if (limited(a.user.id)) return res.status(429).json({ error: { message: 'Trop de tentatives, réessayez dans une minute.' } });

  let body = req.body;
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
  const plan = body && typeof body.plan === 'string' && /^[a-z0-9_-]{2,30}$/.test(body.plan) ? body.plan : null;
  if (!plan) return res.status(400).json({ error: { message: 'Forfait invalide' } });
  // Forfait lu dans le catalogue du fondateur (base de données) ; variables d'environnement en repli pour Starter/Pro
  const rowsP = await sbUser('/rest/v1/rpc/get_catalog', a.token, { method: 'POST', body: '{}' }).catch(() => null);
  const cat = rowsP && Array.isArray(rowsP.plans) ? rowsP.plans.find(x => x.id === plan) : null;
  if (!cat || cat.quote_only) return res.status(400).json({ error: { message: 'Ce forfait n\'est pas disponible au paiement en ligne.' } });
  const priceFromDb = await sbUser('/rest/v1/rpc/plan_payment_ids', a.token, { method: 'POST', body: JSON.stringify({ p_plan: plan }) }).catch(() => null);
  const price = (priceFromDb && priceFromDb.stripe_price_id) || (plan === 'starter' ? process.env.STRIPE_PRICE_STARTER : plan === 'pro' ? process.env.STRIPE_PRICE_PRO : null);
  if (!price) return res.status(400).json({ error: { message: 'Prix Stripe non configuré pour ce forfait.' } });

  try {
    // Déjà un abonnement/essai pour cette organisation ? alors pas de nouvel essai gratuit.
    const rows = await sbUser('/rest/v1/subscriptions?select=stripe_customer,stripe_subscription,status,expires_at&org=eq.' + encodeURIComponent(a.org), a.token);
    const cur = Array.isArray(rows) && rows[0];
    if (cur && cur.stripe_subscription && cur.status === 'active' && new Date(cur.expires_at) > new Date()) {
      return res.status(409).json({ error: { message: 'Un abonnement est déjà actif. Utilisez « Gérer mon abonnement ».' } });
    }
    const trial = Math.max(0, Math.min(90, cat.trial_days != null ? cat.trial_days : (parseInt(process.env.STRIPE_TRIAL_DAYS || '7', 10) || 0)));
    const site = siteUrl(req);
    const params = {
      mode: 'subscription',
      line_items: { 0: { price, quantity: 1 } },
      client_reference_id: a.org,
      allow_promotion_codes: 'true',
      success_url: site + '/app.html?paid=1',
      cancel_url: site + '/app.html?paid=0',
      subscription_data: { metadata: { org: a.org, plan } }
    };
    if (!cur && trial > 0) params.subscription_data.trial_period_days = trial;
    if (cur && cur.stripe_customer) params.customer = cur.stripe_customer; else params.customer_email = a.user.email;
    const s = await stripe('POST', '/v1/checkout/sessions', params);
    return res.status(200).json({ url: s.url });
  } catch (e) {
    return res.status(502).json({ error: { message: 'Impossible de créer le paiement. Réessayez.' } });
  }
}
