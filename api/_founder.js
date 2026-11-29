// Contrôle fondateur côté serveur : la décision est prise par la BASE (fonction is_founder()),
// qui exige une session de niveau aal2 (MFA validée) dès que la MFA est rendue obligatoire.
// Aucune de ces routes ne se fie au profil lu côté navigateur ni à un rôle envoyé par le client.
import { SUPABASE_URL, SUPABASE_ANON_KEY } from './_stripe.js';

export async function isFounderSession(token) {
  if (!token) return false;
  try {
    const r = await fetch(SUPABASE_URL + '/rest/v1/rpc/is_founder', {
      method: 'POST',
      headers: { apikey: SUPABASE_ANON_KEY, Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' },
      body: '{}'
    });
    return r.ok && (await r.json()) === true;
  } catch (e) { return false; }
}
