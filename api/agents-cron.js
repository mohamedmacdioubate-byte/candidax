// Vercel Cron (quotidien) — exécute les agents côté serveur : facturation (rappels), modération, nettoyage.
// Vercel envoie automatiquement « Authorization: Bearer CRON_SECRET » : définissez CRON_SECRET dans Vercel.
import { sbService } from './_stripe.js';
import { dispatchDue } from './_integ.js';
import { sendDigests, sendBillingReminders } from './_mail.js';
import { runChecks, recordSamples } from '../lib/h/health.js';
import { tracked, logAgent } from './_agentlog.js';

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  const secret = process.env.CRON_SECRET;
  if (!secret || (req.headers.authorization || '') !== 'Bearer ' + secret) return res.status(401).json({ error: 'Non autorisé' });
  try {
    const out = await sbService('agents_daily_run', {});
    const webhooks = await tracked('webhooks', () => dispatchDue(null), v => JSON.stringify(v || {}).slice(0, 200));
    const emails = await tracked('digest', async () => { const r = await sendDigests(); try { r.billing = await sendBillingReminders(); } catch (e) { r.billing_error = true; } if (r && r.enabled && r.failed) throw new Error(r.failed + ' envoi(s) en échec'); return r; },
      v => v && v.enabled === false ? 'RESEND_API_KEY absente : aucun e-mail envoyé' : JSON.stringify(v || {}));
    await tracked('perf', async () => { await recordSamples(await runChecks()); return true; });
    return res.status(200).json(typeof out === 'object' && out ? Object.assign({}, out, { webhooks, emails }) : { result: out, webhooks, emails });
  }
  catch (e) {
    for (const a of ['billing', 'moderation', 'ai_hub']) await logAgent(a, false, 0, 'agents_daily_run a échoué : script SQL non à jour ? (' + String((e && e.message) || e).slice(0, 120) + ')');
    return res.status(500).json({ error: 'Exécution échouée' });
  }
}
