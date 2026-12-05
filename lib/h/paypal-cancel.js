// Vercel Serverless — annule l'abonnement PayPal de l'organisation connectée
// POST /api/paypal-cancel → { ok: true }
import { sameOrigin, authEntreprise, sbUser } from '../../api/_stripe.js';
import { pp, ppConfigured } from '../../api/_paypal.js';

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ error: { message: 'Méthode non autorisée' } });
  if (!sameOrigin(req)) return res.status(403).json({ error: { message: 'Origine non autorisée' } });
  if (!ppConfigured()) return res.status(500).json({ error: { message: 'PayPal non configuré.' } });
  const a = await authEntreprise(req).catch(() => null);
  if (!a) return res.status(401).json({ error: { message: 'Session invalide ou expirée' } });
  if (a.role !== 'entreprise' || !a.org) return res.status(403).json({ error: { message: 'Réservé aux comptes entreprise' } });
  try {
    const id = await sbUser('/rest/v1/rpc/my_paypal_subscription', a.token, { method: 'POST', body: '{}' });
    if (!id) return res.status(404).json({ error: { message: 'Aucun abonnement PayPal à annuler.' } });
    await pp('POST', '/v1/billing/subscriptions/' + encodeURIComponent(id) + '/cancel', { reason: 'Annulé par le client depuis CANDIDAX' });
    return res.status(200).json({ ok: true });
  } catch (e) {
    return res.status(502).json({ error: { message: 'Annulation impossible pour le moment. Réessayez.' } });
  }
}
