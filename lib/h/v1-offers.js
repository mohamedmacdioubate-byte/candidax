// GET /api/v1/offers — liste des offres de l'organisation (clé API, lecture seule)
import { sbService } from '../../api/_stripe.js';
import { apiAuth, pageParams } from '../../api/_integ.js';

export default async function handler(req, res) {
  const c = await apiAuth(req, res, 'offers:read'); if (!c) return;
  const { limit, offset } = pageParams(req.query || {});
  try {
    const data = await sbService('api_offers', { p_org: c.org, p_limit: limit, p_offset: offset });
    return res.status(200).json({ data, limit, offset });
  } catch (e) { return res.status(500).json({ error: 'server_error' }); }
}
