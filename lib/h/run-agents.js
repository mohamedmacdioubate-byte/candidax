// POST /api/run-agents — le fondateur lance maintenant les agents « serveur » (webhooks, e-mails, santé).
// Même travail que le cron quotidien, mais déclenché depuis l'espace Fondateur (aucun CRON_SECRET requis ici : la session fondateur est vérifiée).
import { sameOrigin } from '../../api/_stripe.js';
import { isFounderSession } from '../../api/_founder.js';
import { dispatchDue } from '../../api/_integ.js';
import { sendDigests, sendBillingReminders } from '../../api/_mail.js';
import { runChecks, recordSamples } from './health.js';
import { tracked } from '../../api/_agentlog.js';

const rate = new Map();
function limited(k) { const n = Date.now(), a = (rate.get(k) || []).filter(t => n - t < 60000); if (a.length >= 4) { rate.set(k, a); return true; } a.push(n); rate.set(k, a); return false; }

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ error: { message: 'Méthode non autorisée' } });
  if (!sameOrigin(req)) return res.status(403).json({ error: { message: 'Origine non autorisée' } });
  const m = /^Bearer (.+)$/.exec(req.headers.authorization || '');
  const token = m ? m[1] : null;
  if (!(await isFounderSession(token))) return res.status(403).json({ error: { message: 'Réservé au fondateur' } });
  if (limited(token.slice(-24))) return res.status(429).json({ error: { message: 'Trop d\'exécutions, réessayez dans une minute.' } });
  const out = {};
  try { out.webhooks = await tracked('webhooks', () => dispatchDue(null), v => JSON.stringify(v || {}).slice(0, 200)); } catch (e) { out.webhooks = { error: true }; }
  try {
    out.emails = await tracked('digest', async () => { const r = await sendDigests(); try { r.billing = await sendBillingReminders(); } catch (e) { r.billing_error = true; } if (r && r.enabled && r.failed) throw new Error(r.failed + ' envoi(s) en échec'); return r; },
      v => v && v.enabled === false ? 'RESEND_API_KEY absente : aucun e-mail envoyé' : JSON.stringify(v || {}));
  } catch (e) { out.emails = { error: true }; }
  try { await tracked('perf', async () => { await recordSamples(await runChecks()); return true; }); out.perf = true; } catch (e) { out.perf = false; }
  return res.status(200).json({ ok: true, webhooks: !!out.webhooks && !out.webhooks.error, emails: !(out.emails && out.emails.error), perf: out.perf });
}
