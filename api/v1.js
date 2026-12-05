// API publique v1 (offres, candidatures) — /api/v1/offers et /api/v1/applications sont réécrites vers ce fichier.
import offers from '../lib/h/v1-offers.js';
import applications from '../lib/h/v1-applications.js';
export default async function handler(req, res) {
  const r = String((req.query && req.query.r) || '');
  if (r === 'offers') return offers(req, res);
  if (r === 'applications') return applications(req, res);
  return res.status(404).json({ error: { message: 'Ressource inconnue.' } });
}
