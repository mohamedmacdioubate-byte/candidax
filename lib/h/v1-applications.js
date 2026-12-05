// GET /api/v1/applications?offer=<uuid>&since=<ISO>&limit=&offset= — candidatures de l'organisation (lecture seule).
// Les textes de CV et lettres de motivation ne sont volontairement pas exposés.
import { sbService } from '../../api/_stripe.js';
import { apiAuth, pageParams } from '../../api/_integ.js';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export default async function handler(req, res) {
  const c = await apiAuth(req, res, 'applications:read'); if (!c) return;
  const q = req.query || {}, { limit, offset } = pageParams(q);
  let offer = null, since = null;
  if (q.offer) { if (!UUID.test(String(q.offer))) return res.status(400).json({ error: 'invalid_offer' }); offer = String(q.offer); }
  if (q.since) { const d = new Date(String(q.since)); if (isNaN(d.getTime())) return res.status(400).json({ error: 'invalid_since' }); since = d.toISOString(); }
  try {
    const data = await sbService('api_applications', { p_org: c.org, p_offer: offer, p_since: since, p_limit: limit, p_offset: offset });
    return res.status(200).json({ data, limit, offset });
  } catch (e) { return res.status(500).json({ error: 'server_error' }); }
}
