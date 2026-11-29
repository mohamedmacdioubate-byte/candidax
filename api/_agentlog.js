// Journal d'exécution des agents (alimente « Statut réel des agents » côté fondateur). Jamais bloquant.
import { sbService } from './_stripe.js';

export async function logAgent(agent, ok, ms, detail) {
  try { await sbService('agent_log', { p_agent: agent, p_ok: !!ok, p_ms: Math.round(ms || 0), p_detail: String(detail || '').slice(0, 300) }); } catch (e) {}
}

// Exécute une tâche, enregistre son résultat, et renvoie sa valeur (null si échec)
export async function tracked(agent, fn, describe) {
  const t = Date.now();
  try { const v = await fn(); await logAgent(agent, true, Date.now() - t, describe ? describe(v) : ''); return v; }
  catch (e) { await logAgent(agent, false, Date.now() - t, String((e && e.message) || e)); return null; }
}
