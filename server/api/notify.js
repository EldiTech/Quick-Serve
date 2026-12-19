import { makeHandler, BadRequest } from '../lib/http.js';
import { notifyOrder } from '../lib/notify.js';
import { realDeps } from '../lib/firebase.js';

export const methods = {
  POST: async ({ deps, uid, body }) => {
    const orderId = body?.orderId;
    if (typeof orderId !== 'string' || orderId.length === 0 || orderId.length > 128) {
      throw new BadRequest('orderId must be a non-empty string up to 128 characters');
    }
    const { sent } = await notifyOrder({
      store: deps.store, sender: deps.sender, uid, orderId, nowMs: Date.now(),
    });
    return { status: 200, json: { sent } };
  },
};

export default makeHandler({
  getDeps: realDeps, // called per request, builds the Firebase connection once
  methods,
});
