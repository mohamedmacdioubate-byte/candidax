// Vercel Serverless — ouvre le portail Stripe (changer de carte, annuler, factures)
// POST /api/stripe-portal → { url }
import { sameOrigin, stripe, authEntreprise, sbUser, siteUrl } from '../../api/_stripe.js';

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ error: { message: 'Méthode non autorisée' } });
  if (!sameOrigin(req)) return res.status(403).json({ error: { message: 'Origine non autorisée' } });
  if (!process.env.STRIPE_SECRET_KEY) return res.status(500).json({ error: { message: 'Paiement par carte non configuré.' } });
  const a = await authEntreprise(req).catch(() => null);
  if (!a) return res.status(401).json({ error: { message: 'Session invalide ou expirée' } });
  if (a.role !== 'entreprise' || !a.org) return res.status(403).json({ error: { message: 'Réservé aux comptes entreprise' } });
  try {
    const cus = await sbUser('/rest/v1/rpc/my_stripe_customer', a.token, { method: 'POST', body: '{}' });
    if (!cus) return res.status(404).json({ error: { message: 'Aucun abonnement par carte à gérer.' } });
    const s = await stripe('POST', '/v1/billing_portal/sessions', { customer: cus, return_url: siteUrl(req) + '/app.html' });
    return res.status(200).json({ url: s.url });
  } catch (e) {
    return res.status(502).json({ error: { message: 'Portail indisponible. Réessayez.' } });
  }
}
