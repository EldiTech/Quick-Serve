// The words of each notification, built on the server from the order. Text
// that came from the order is cut to fit; parts that are missing are dropped.
// Times are Manila's (UTC+8, no daylight saving).
import { pickupCode, pesos, itemCount } from './orders.js';

const OFFSET = 8 * 60 * 60 * 1000;
const DAY = 24 * 60 * 60 * 1000;
const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

const wallDay = (ms) => Math.floor((ms + OFFSET) / DAY);

/** At most `max` characters: longer text keeps max - 1 and ends with "…". */
export function clip(s, max) {
  const chars = Array.from(String(s ?? '').trim());
  return chars.length <= max ? chars.join('') : `${chars.slice(0, max - 1).join('')}…`;
}

/** "Pickup as soon as possible", "Pickup 2:30 PM", "Pickup tomorrow 2:30 PM", "Pickup Tue 16 Dec 2:30 PM"; '' with no time. */
export function pickupWords(pickup, nowMs) {
  if (pickup?.asap) return 'Pickup as soon as possible';
  if (typeof pickup?.atMs !== 'number') return '';
  const w = new Date(pickup.atMs + OFFSET);
  const hour = w.getUTCHours();
  const time = `${hour % 12 === 0 ? 12 : hour % 12}:${String(w.getUTCMinutes()).padStart(2, '0')} ${hour < 12 ? 'AM' : 'PM'}`;
  const diff = wallDay(pickup.atMs) - wallDay(nowMs);
  if (diff === 0) return `Pickup ${time}`;
  if (diff === 1) return `Pickup tomorrow ${time}`;
  return `Pickup ${WEEKDAYS[w.getUTCDay()]} ${w.getUTCDate()} ${MONTHS[w.getUTCMonth()]} ${time}`;
}

const join = (parts) => parts.filter(Boolean).join(' · ');

/** {title, body} for an event (see eventFor) on an order (see readOrder). */
export function messageFor(event, order, nowMs) {
  const code = pickupCode(order.id);
  const name = clip(order.customerName, 40);
  const who = name || 'A customer';
  const store = clip(order.storeName, 40);
  // A missing name must not leave a title starting with a space.
  const storeTitle = store || 'The store';
  const total = pesos(order.total);
  const pickup = pickupWords(order.pickup, nowMs);
  switch (event) {
    case 'placed':
      return { title: `New order · ${code}`, body: join([name, itemCount(order.itemCount), total, pickup]) };
    case 'receipt':
      return { title: `Check payment · ${code}`, body: `${who} sent a GCash receipt for ${total}` };
    case 'cancelled': {
      const sent = ['checking', 'received', 'rejected'].includes(order.payment?.state);
      return {
        title: `Order cancelled · ${code}`,
        body: `${who} cancelled.${sent ? ' Send their payment back by GCash.' : ''}`,
      };
    }
    case 'confirmed':
      return { title: `${storeTitle} confirmed your payment`, body: join([code, pickup]) };
    case 'rejected':
      return {
        title: `${storeTitle} couldn't find your payment`,
        body: `"${clip(order.payment?.note, 100)}". Send the receipt again.`,
      };
    case 'ready':
      return { title: 'Your order is ready!', body: `Show ${code} at the ${store || "store"} counter.` };
    case 'declined':
      return {
        title: `${storeTitle} declined your order`,
        body: `"${clip(order.reason, 100)}". If you paid, they'll send it back by GCash.`,
      };
    default:
      throw new Error(`Unknown event: ${event}`);
  }
}
