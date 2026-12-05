// Envoi des webhooks en attente. Appelé : par le cron quotidien (agents-cron), et par l'application
// (jeton de l'utilisateur) juste après un évènement : seule son organisation est traitée.
import { authEntreprise, sameOrigin } from '../../api/_stripe.js';
import { dispatchDue } from '../../api/_integ.js';

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ error: 'Méthode non autorisée' });
  const secret = process.env.CRON_SECRET;
  const bearer = (req.headers.authorization || '');
  try {
    if (secret && bearer === 'Bearer ' + secret) return res.status(200).json(await dispatchDue(null));
    if (!sameOrigin(req)) return res.status(403).json({ error: 'Origine refusée' });
    const a = await authEntreprise(req);
    if (!a || a.role !== 'entreprise' || !a.org) return res.status(401).json({ error: 'Non autorisé' });
    return res.status(200).json(await dispatchDue(a.org));
  } catch (e) { return res.status(500).json({ error: 'Envoi impossible' }); }
}
