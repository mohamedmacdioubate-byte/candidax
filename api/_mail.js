// Résumé quotidien des candidatures envoyé aux entreprises (via Resend). Aucune donnée de candidat dans l'e-mail.
import { sbService } from './_stripe.js';

const siteUrl = () => process.env.SITE_URL || 'https://candidax.vercel.app';

const esc = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

export function buildDigest(org) {
  const lines = (org.items || []).map(i => `• ${i.title} : ${i.count} nouvelle(s) candidature(s)`);
  const text = `Bonjour,\n\nVous avez reçu ${org.total} nouvelle(s) candidature(s) depuis votre dernier résumé :\n\n${lines.join('\n')}\n\nConnectez-vous pour les consulter : ${siteUrl()}\n\nPour ne plus recevoir ce résumé : Paramètres > Notifications (propriétaire du compte).\n— CANDIDAX`;
  const html = `<p>Bonjour,</p><p>Vous avez reçu <b>${Number(org.total)}</b> nouvelle(s) candidature(s) depuis votre dernier résumé :</p><ul>${(org.items || []).map(i => `<li>${esc(i.title)} : <b>${Number(i.count)}</b></li>`).join('')}</ul><p><a href="${esc(siteUrl())}">Consulter les candidatures</a></p><p style="color:#666;font-size:12px">Pour ne plus recevoir ce résumé : Paramètres &gt; Notifications (propriétaire du compte). — CANDIDAX</p>`;
  return { text, html, subject: `📬 ${org.total} nouvelle(s) candidature(s) sur CANDIDAX` };
}

export async function sendDigests() {
  if (!process.env.RESEND_API_KEY) return { enabled: false, sent: 0 };
  const orgs = await sbService('notif_digest_claim', {});
  let sent = 0, failed = 0;
  for (const o of Array.isArray(orgs) ? orgs : []) {
    try {
      const m = buildDigest(o);
      const r = await fetch('https://api.resend.com/emails', { method: 'POST',
        headers: { Authorization: 'Bearer ' + process.env.RESEND_API_KEY, 'content-type': 'application/json' },
        body: JSON.stringify({ from: process.env.RESEND_FROM || 'CANDIDAX <onboarding@resend.dev>', to: o.to.slice(0, 20), subject: m.subject, text: m.text, html: m.html }) });
      if (!r.ok) { failed++; continue; }
      await sbService('notif_digest_done', { p_org: o.org }); sent++;
    } catch (e) { failed++; }
  }
  return { enabled: true, sent, failed };
}

// Rappels d'échéance (essai qui se termine, abonnement manuel à renouveler, abonnement expiré). Une seule fois par échéance. Aucun montant ni donnée de candidat.
const MSG = {
  trial_ending: ['Votre essai CANDIDAX se termine bientôt', 'Votre essai gratuit se termine dans moins de 3 jours. Choisissez un forfait pour continuer à utiliser CANDIDAX sans interruption.'],
  expiring: ['Votre abonnement CANDIDAX arrive à échéance', 'Votre abonnement arrive à échéance dans moins de 3 jours. Pensez à le renouveler pour éviter une interruption.'],
  expired: ['Votre abonnement CANDIDAX a expiré', 'Votre abonnement a expiré. Renouvelez-le pour retrouver l\'accès complet à votre espace.']
};
export async function sendBillingReminders() {
  if (!process.env.RESEND_API_KEY) return { enabled: false, sent: 0 };
  const list = await sbService('billing_reminders_claim', {});
  let sent = 0, failed = 0;
  for (const o of Array.isArray(list) ? list : []) {
    const m = MSG[o.kind]; if (!m) continue;
    try {
      const url = siteUrl();
      const text = `Bonjour,\n\n${m[1]}\n\nAbonnement : ${url}\n\n— L'équipe CANDIDAX`;
      const html = `<p>Bonjour,</p><p>${esc(m[1])}</p><p><a href="${esc(url)}">Ouvrir mon abonnement</a></p><p>— L'équipe CANDIDAX</p>`;
      const r = await fetch('https://api.resend.com/emails', { method: 'POST',
        headers: { Authorization: 'Bearer ' + process.env.RESEND_API_KEY, 'content-type': 'application/json' },
        body: JSON.stringify({ from: process.env.RESEND_FROM || 'CANDIDAX <onboarding@resend.dev>', to: o.to.slice(0, 5), subject: m[0], text, html }) });
      if (!r.ok) { failed++; continue; }
      await sbService('billing_reminder_done', { p_org: o.org, p_kind: o.kind, p_expires: o.expires_at }); sent++;
    } catch (e) { failed++; }
  }
  return { enabled: true, sent, failed };
}
