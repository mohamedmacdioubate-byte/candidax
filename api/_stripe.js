// Utilitaires Stripe / Supabase partagés (le préfixe _ empêche Vercel d'en faire une route publique).
// Aucune dépendance : appels REST directs.
export const SUPABASE_URL = process.env.SUPABASE_URL || 'https://pgepwkurvzptmcoxvpma.supabase.co';
export const SUPABASE_ANON_KEY = process.env.SUPABASE_ANON_KEY || 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InBnZXB3a3VydnpwdG1jb3h2cG1hIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODc3NDUxMzUsImV4cCI6MjEwMzMyMTEzNX0.raTuycDw5XkjF7tW991tATH_at-kX8De7onFKyFcFuI';
export const STRIPE_API = process.env.STRIPE_API_BASE || 'https://api.stripe.com';

export function sameOrigin(req) {
  const o = req.headers.origin;
  if (!o) return true;
  try { if (new URL(o).host === req.headers.host) return true; } catch (e) {}
  return (process.env.ALLOWED_ORIGINS || '').split(',').map(s => s.trim()).filter(Boolean).indexOf(o) >= 0;
}

export function form(obj) {
  const p = new URLSearchParams();
  (function walk(o, prefix) {
    Object.keys(o).forEach(k => {
      const v = o[k]; if (v === undefined || v === null) return;
      const key = prefix ? prefix + '[' + k + ']' : k;
      if (typeof v === 'object') walk(v, key); else p.append(key, String(v));
    });
  })(obj, '');
  return p.toString();
}

export async function stripe(method, path, data) {
  const r = await fetch(STRIPE_API + path, {
    method,
    headers: { Authorization: 'Bearer ' + process.env.STRIPE_SECRET_KEY, 'Content-Type': 'application/x-www-form-urlencoded' },
    body: data ? form(data) : undefined
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) { const e = new Error((j.error && j.error.message) || 'Erreur Stripe'); e.status = r.status; throw e; }
  return j;
}

export async function sbUser(path, token, init) {
  const r = await fetch(SUPABASE_URL + path, Object.assign({
    headers: { apikey: SUPABASE_ANON_KEY, Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' }
  }, init || {}));
  return r.ok ? r.json() : null;
}

// Vérifie le jeton et renvoie { user, org, role } ou null
export async function authEntreprise(req) {
  const auth = req.headers.authorization || '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
  if (!token) return null;
  const user = await sbUser('/auth/v1/user', token);
  if (!user || !user.id) return null;
  const prof = await sbUser('/rest/v1/profiles?select=role,is_founder&id=eq.' + encodeURIComponent(user.id), token);
  const p = Array.isArray(prof) && prof[0];
  if (!p || p.role !== 'entreprise') return { token, user, org: '', role: p && p.role };
  const org = await sbUser('/rest/v1/rpc/my_org', token, { method: 'POST', body: '{}' });
  return { token, user, org: String(org || '').toLowerCase(), role: p.role };
}

// Appel serveur avec la clé service_role (jamais exposée au navigateur)
export async function sbService(fn, args) {
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!key) throw new Error('SUPABASE_SERVICE_ROLE_KEY manquante');
  const r = await fetch(SUPABASE_URL + '/rest/v1/rpc/' + fn, {
    method: 'POST',
    headers: Object.assign({ apikey: key, 'Content-Type': 'application/json' }, key.startsWith('sb_') ? {} : { Authorization: 'Bearer ' + key }),
    body: JSON.stringify(args)
  });
  const t = await r.text();
  if (!r.ok) throw new Error('Supabase ' + fn + ' : ' + t.slice(0, 200));
  try { return JSON.parse(t); } catch (e) { return t; }
}

export function siteUrl(req) {
  const proto = (req.headers['x-forwarded-proto'] || 'https').split(',')[0];
  return process.env.SITE_URL || (proto + '://' + req.headers.host);
}
