// Point d'entrée unique des petits services (limite Vercel : 12 fonctions max sur l'offre gratuite).
// Les anciennes adresses (/api/ice, /api/health…) sont conservées par des réécritures dans vercel.json.
import ice from '../lib/h/ice.js';
import health from '../lib/h/health.js';
import paymentTest from '../lib/h/payment-test.js';
import stripePortal from '../lib/h/stripe-portal.js';
import paypalCancel from '../lib/h/paypal-cancel.js';
import webhookDispatch from '../lib/h/webhook-dispatch.js';
import source from '../lib/h/source.js';
import runAgents from '../lib/h/run-agents.js';
const FN = { ice, health, 'payment-test': paymentTest, 'stripe-portal': stripePortal, 'paypal-cancel': paypalCancel, 'webhook-dispatch': webhookDispatch, source, 'run-agents': runAgents };
export default async function handler(req, res) {
  const fn = String((req.query && req.query.fn) || '');
  const h = Object.prototype.hasOwnProperty.call(FN, fn) ? FN[fn] : null;
  if (!h) return res.status(404).json({ error: { message: 'Service inconnu.' } });
  return h(req, res);
}
