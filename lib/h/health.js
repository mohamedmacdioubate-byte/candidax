// Vercel Serverless — Agent Santé : état des services (réservé au fondateur)
// GET /api/health → { checks: [{ id, label, ok, detail, ms }] }
import { sbUser, sbService, SUPABASE_URL, SUPABASE_ANON_KEY, STRIPE_API } from '../../api/_stripe.js';
import { ppConfigured, ppToken } from '../../api/_paypal.js';
import * as hub from '../../api/_hub.js';
import { isFounderSession } from '../../api/_founder.js';

async function timed(fn) { const t = Date.now(); try { const d = await fn(); return Object.assign({ ok: true }, d || {}, { ms: Date.now() - t }); } catch (e) { return { ok: false, detail: String(e.message || e).slice(0, 120), ms: Date.now() - t }; } }


// Enregistre les mesures de durée pour le suivi des performances (au mieux, jamais bloquant)
export async function recordSamples(checks) {
  try {
    const rows = checks.filter(c => c.ms != null).map(c => ({ id: c.id, ok: !!c.ok, ms: c.ms }));
    if (rows.length) await sbService('perf_record', { p_rows: rows });
  } catch (e) {}
}

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  const auth = req.headers.authorization || ''; const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
  const user = token ? await sbUser('/auth/v1/user', token).catch(() => null) : null;
  if (!user || !user.id) return res.status(401).json({ error: { message: 'Session invalide ou expirée' } });
  if (!(await isFounderSession(token))) return res.status(403).json({ error: { message: 'Réservé au fondateur (session avec double authentification requise)' } });

  const checks = await runChecks();
  await recordSamples(checks);
  return res.status(200).json({ checks, at: new Date().toISOString() });
}

// Exécute toutes les vérifications (utilisé par la page fondateur et par le cron quotidien)
export async function runChecks() {
  const env = k => !!process.env[k];
  const checks = [];
  checks.push(Object.assign({ id: 'db', label: 'Base de données (Supabase)' }, await timed(async () => {
    const r = await fetch(SUPABASE_URL + '/rest/v1/', { headers: { apikey: SUPABASE_ANON_KEY } });
    if (!r.ok && r.status !== 401 && r.status !== 404) throw new Error('HTTP ' + r.status); return { detail: 'Joignable' };
  })));
  checks.push(Object.assign({ id: 'ai', label: 'AI Hub (IA gratuite)' }, await timed(async () => {
    const cfg = await hub.loadConfig(true);
    const usable = cfg.filter(p => p.role !== 'off' && !hub.eligibility(p, {}));
    if (!usable.length) throw new Error('Aucun fournisseur utilisable : ajoutez une clé dans 🧠 AI Hub (ou le script 23 n\'est pas exécuté)');
    return { detail: usable.length + ' fournisseur(s) utilisable(s)' + (hub.secretConfigured() ? '' : ' · AI_HUB_SECRET absent (clés via variables Vercel uniquement)') };
  })));
  checks.push({ id: 'serp', label: 'Sourcing (SerpAPI)', ok: env('SERPAPI_KEY'), detail: env('SERPAPI_KEY') ? 'Clé présente' : 'SERPAPI_KEY manquante' });
  if (env('STRIPE_SECRET_KEY')) {
    checks.push(Object.assign({ id: 'stripe', label: 'Stripe' }, await timed(async () => {
      const r = await fetch(STRIPE_API + '/v1/prices?limit=1', { headers: { Authorization: 'Bearer ' + process.env.STRIPE_SECRET_KEY } });
      if (!r.ok) throw new Error('Clé refusée (HTTP ' + r.status + ')'); return { detail: 'Clé valide' };
    })));
  } else checks.push({ id: 'stripe', label: 'Stripe', ok: false, detail: 'STRIPE_SECRET_KEY manquante' });
  const sw = env('STRIPE_WEBHOOK_SECRET') && env('SUPABASE_SERVICE_ROLE_KEY') && env('STRIPE_PRICE_STARTER') && env('STRIPE_PRICE_PRO');
  checks.push({ id: 'stripe_cfg', label: 'Stripe : webhook et prix', ok: sw, detail: sw ? 'Complet' : 'Variables manquantes (voir README)' });
  if (ppConfigured()) {
    checks.push(Object.assign({ id: 'paypal', label: 'PayPal' }, await timed(async () => { await ppToken(); return { detail: 'Identifiants valides' }; })));
  } else checks.push({ id: 'paypal', label: 'PayPal', ok: false, detail: 'PAYPAL_CLIENT_ID / SECRET manquants' });
  const pc = env('PAYPAL_WEBHOOK_ID') && env('PAYPAL_PLAN_STARTER') && env('PAYPAL_PLAN_PRO');
  checks.push({ id: 'paypal_cfg', label: 'PayPal : webhook et plans', ok: pc, detail: pc ? 'Complet' : 'Variables manquantes (voir README)' });
  checks.push({ id: 'weekly', label: 'Rapport hebdomadaire par e-mail', ok: env('RESEND_API_KEY') && env('FOUNDER_EMAIL'), detail: env('RESEND_API_KEY') && env('FOUNDER_EMAIL') ? 'E-mail activé' : 'Optionnel : RESEND_API_KEY et FOUNDER_EMAIL (sinon alerte dans l\'app uniquement)' });
  checks.push({ id: 'digest', label: 'Résumé quotidien aux entreprises (e-mail)', ok: env('RESEND_API_KEY'), detail: env('RESEND_API_KEY') ? 'Resend configuré' + (env('RESEND_FROM') ? '' : ' · RESEND_FROM absent : envoi limité à votre adresse de test') : 'Optionnel : RESEND_API_KEY (sinon pas d\'e-mail)' });
  checks.push({ id: 'cron', label: 'Agents quotidiens (cron)', ok: env('CRON_SECRET') && env('SUPABASE_SERVICE_ROLE_KEY'), detail: env('CRON_SECRET') ? 'CRON_SECRET présent' : 'CRON_SECRET manquant' });
  return checks;
}
