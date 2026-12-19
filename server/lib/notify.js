// Works out whether an order is due a notification and sends it. The caller
// only names an order: what to send, to whom, and whether it is still wanted
// all come from the order itself.
import { eventFor } from './events.js';
import { messageFor } from './words.js';
import { deviceId } from './devices.js';
import { Forbidden } from './http.js';

const FRESH_MS = 10 * 60 * 1000;
const WEB_LINK = 'https://quick-serve-7ec9c.web.app/store?order=';
const DEAD_TOKEN_CODES = [
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
];

function buildMessage({ event, side, order, words }) {
  const message = {
    notification: { title: words.title, body: words.body },
    data: { orderId: order.id, storeId: order.storeId, side, event },
    android: {
      priority: 'high',
      notification: {
        channelId: side === 'store' ? 'store_orders' : 'order_updates',
        tag: `${order.id}-${side}`,
      },
    },
  };
  if (side === 'store') {
    message.webpush = {
      fcmOptions: { link: `${WEB_LINK}${order.id}` },
      notification: { tag: `${order.id}-store`, icon: '/img/quickserve_mark.png' },
    };
  }
  return message;
}

/**
 * Sends the notification an order is due, once. Throws Forbidden when `uid`
 * may not ask for it. Resolves to {sent}: how many devices were reached.
 */
export async function notifyOrder({ store, sender, uid, orderId, nowMs }) {
  const order = await store.getOrder(orderId);
  if (!order) return { sent: 0 };

  const due = eventFor(order);
  if (!due) return { sent: 0 };
  const { event, to: side, askedBy } = due;

  const mayAsk = askedBy === 'customer'
    ? uid === order.uid
    : await store.isMember(order.storeId, uid);
  if (!mayAsk) throw new Forbidden('not allowed to ask for this notification');

  if (nowMs - order.updatedAtMs > FRESH_MS) return { sent: 0 };
  const claimKey = `${orderId}_${event}_${order.updatedAtMs}`;
  if (!(await store.claimSend(claimKey))) return { sent: 0 };

  // From here a failure must not eat the notification: give the claim back so
  // the caller's retry can send it.
  let tokens;
  let results;
  try {
    const uids = side === 'store' ? await store.memberUids(order.storeId) : [order.uid];
    const seen = new Set();
    const devices = [];
    for (const d of await store.devicesOf(uids)) {
      if (typeof d.token !== 'string' || seen.has(d.token)) continue;
      seen.add(d.token);
      devices.push(d);
    }
    if (devices.length === 0) return { sent: 0 };
    tokens = devices.map((d) => d.token);
    const message = buildMessage({ event, side, order, words: messageFor(event, order, nowMs) });
    results = await sender.send(tokens, message);
  } catch (err) {
    try { await store.releaseClaim(claimKey); } catch (e) { console.error('could not release claim', e); }
    throw err;
  }

  let sent = 0;
  for (let i = 0; i < tokens.length; i++) {
    const r = results[i];
    if (r?.ok) sent++;
    else if (DEAD_TOKEN_CODES.includes(r?.code)) {
      // tidying up is best effort: the notification itself already went out
      try { await store.deleteDevice(deviceId(tokens[i])); } catch (e) { console.error('could not remove dead device', e); }
    }
  }
  return { sent };
}
