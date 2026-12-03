// Point d'entrée unique des petits services (limite Vercel : 12 fonctions max sur l'offre gratuite).
// Les anciennes adresses (/api/ice, /api/health…) sont conservées par des réécritures dans vercel.json.
import ice from './_h/ice.js';
import health from './_h/health.js';
import paymentTest from './_h/payment-test.js';
import stripePortal from './_h/stripe-portal.js';
import paypalCancel from './_h/paypal-cancel.js';
import webhookDispatch from './_h/webhook-dispatch.js';
import source from './_h/source.js';
const FN = { ice, health, 'payment-test': paymentTest, 'stripe-portal': stripePortal, 'paypal-cancel': paypalCancel, 'webhook-dispatch': webhookDispatch, source };
export default async function handler(req, res) {
  const fn = String((req.query && req.query.fn) || '');
  const h = Object.prototype.hasOwnProperty.call(FN, fn) ? FN[fn] : null;
  if (!h) return res.status(404).json({ error: { message: 'Service inconnu.' } });
  return h(req, res);
}
