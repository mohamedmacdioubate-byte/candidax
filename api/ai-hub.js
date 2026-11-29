// Candidax AI Hub — administration (fondateur uniquement). Les clés ne sont JAMAIS renvoyées : seulement « présente / source / 4 derniers caractères ».
import { sameOrigin, sbUser, sbService } from './_stripe.js';
import * as hub from './_hub.js';
import { isFounderSession } from './_founder.js';

async function founder(req) {
  const h = req.headers.authorization || '', token = h.startsWith('Bearer ') ? h.slice(7).trim() : '';
  if (!token) return null;
  const user = await sbUser('/auth/v1/user', token).catch(() => null);
  if (!user || !user.id) return null;
  return (await isFounderSession(token)) ? user : null;   // décision de la base (MFA aal2 incluse)
}

function view(p) {
  const sec = hub.resolveSecret(p), caps = hub.effectiveCaps(p), blocked = p.blocked_until && new Date(p.blocked_until) > new Date();
  const why = hub.eligibility(p, { ignoreBlock: false });
  let status = 'ok';
  if (p.role === 'off') status = 'off'; else if (blocked) status = 'blocked'; else if (/clé|adresse/.test(why)) status = 'no_key'; else if (/quota|limite/.test(why)) status = 'quota'; else if (why) status = 'blocked';
  return {
    id: p.id, label: hub.LABELS[p.id], role: p.role, priority: p.priority, model: p.model, base_url: p.base_url, mode: p.mode,
    daily_limit: p.daily_limit, monthly_limit: p.monthly_limit, minute_limit: p.minute_limit, caps,
    has_key: p.id === 'ollama' ? !!hub.resolveBase(p) : !!sec.key, key_source: sec.source, key_last4: p.key_last4 || '',
    blocked_until: blocked ? p.blocked_until : null, blocked_reason: blocked ? p.blocked_reason : '', paid_authorized_at: p.paid_authorized_at,
    today: p.today || {}, month_requests: Number(p.month_requests) || 0, status, status_detail: why
  };
}

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ error: { message: 'Méthode non autorisée' } });
  if (!sameOrigin(req)) return res.status(403).json({ error: { message: 'Origine refusée' } });
  const user = await founder(req);
  if (!user) return res.status(403).json({ error: { message: 'Réservé au fondateur' } });
  let b = req.body; if (typeof b === 'string') { try { b = JSON.parse(b); } catch (e) { b = {}; } } b = b && typeof b === 'object' ? b : {};
  const id = String(b.provider || '');
  try {
    if (b.action === 'status') {
      const [cfg, stats, byFeature] = await Promise.all([hub.loadConfig(true), sbService('ai_hub_stats', { p_days: 14 }), sbService('ai_hub_by_feature', { p_days: 30 }).catch(() => [])]);
      return res.status(200).json({ providers: cfg.map(view), usage: stats.usage, events: stats.events, byFeature: Array.isArray(byFeature) ? byFeature : [], secretConfigured: hub.secretConfigured() });
    }
    if (hub.PROVIDER_IDS.indexOf(id) < 0) return res.status(400).json({ error: { message: 'Fournisseur inconnu' } });
    if (b.action === 'save') {
      const cur = (await hub.loadConfig(true)).find(p => p.id === id) || {};
      const patch = {}, p = b.patch && typeof b.patch === 'object' ? b.patch : {};
      ['role', 'priority', 'model', 'base_url', 'daily_limit', 'monthly_limit', 'minute_limit', 'mode'].forEach(k => { if (p[k] !== undefined) patch[k] = typeof p[k] === 'number' ? p[k] : String(p[k]).trim(); });
      ['priority', 'daily_limit', 'monthly_limit', 'minute_limit'].forEach(k => { if (patch[k] !== undefined) { const n = parseInt(patch[k], 10); if (isNaN(n) || n < 0) throw Object.assign(new Error('Valeur numérique invalide'), { code: 400 }); patch[k] = n; } });
      if (patch.mode === 'paid_ok' && cur.mode !== 'paid_ok' && b.confirm !== 'JE CONFIRME') throw Object.assign(new Error('Autorisation payante : tapez JE CONFIRME pour valider explicitement.'), { code: 400 });
      const mode = patch.mode || cur.mode, model = patch.model !== undefined ? patch.model : cur.model;
      if (id === 'openrouter' && mode !== 'paid_ok' && !/:free$/.test(model || '')) throw Object.assign(new Error('OpenRouter en mode gratuit : le modèle doit se terminer par « :free ».'), { code: 400 });
      if (typeof p.key === 'string') {
        const k = p.key.trim();
        if (k === '') { patch.key_enc = ''; }
        else {
          if (!hub.secretConfigured()) throw Object.assign(new Error('Variable Vercel AI_HUB_SECRET absente (16 caractères minimum) : impossible de chiffrer la clé. Vous pouvez à la place définir ' + id.toUpperCase() + '_API_KEY dans Vercel.'), { code: 400 });
          if (k.length < 8 || k.length > 400 || /\s/.test(k)) throw Object.assign(new Error('Clé invalide'), { code: 400 });
          patch.key_enc = hub.encryptKey(k); patch.key_last4 = k.slice(-4);
        }
      }
      await sbService('ai_hub_save', { p_id: id, p_patch: patch, p_user: user.id });
      hub.resetCache();
      return res.status(200).json({ ok: true });
    }
    if (b.action === 'set_primary') {
      const cfg = await hub.loadConfig(true);
      for (const p of cfg) if (p.role === 'primary' && p.id !== id) await sbService('ai_hub_save', { p_id: p.id, p_patch: { role: 'secondary' }, p_user: user.id });
      await sbService('ai_hub_save', { p_id: id, p_patch: { role: 'primary', priority: 1 }, p_user: user.id });
      hub.resetCache(); return res.status(200).json({ ok: true });
    }
    if (b.action === 'unblock') { await sbService('ai_hub_unblock', { p_provider: id, p_user: user.id }); hub.resetCache(); return res.status(200).json({ ok: true }); }
    if (b.action === 'test') { const r = await hub.testProvider(id); hub.resetCache(); await sbService('ai_hub_event', { p_provider: id, p_kind: 'test', p_message: r.ok ? 'Test réussi (' + r.ms + ' ms)' : 'Test échoué : ' + r.error, p_user: user.id }).catch(() => {}); return res.status(200).json(r); }
    return res.status(400).json({ error: { message: 'Action inconnue' } });
  } catch (e) {
    return res.status(e.code === 400 || /invalide|inconnu|interdit|modele|role_|url_|mode_/i.test(String(e.message)) ? 400 : 500).json({ error: { message: String(e.message || 'Erreur').replace(/Supabase \w+ : /, '').slice(0, 240) } });
  }
}
