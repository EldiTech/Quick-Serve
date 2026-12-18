// Orders as the store owner page reads and changes them. A port of the app's
// lib/order/order_record.dart and lib/order/pickup.dart: same pickup codes,
// same status words, same changes, so the website never disagrees with it.

export const MAX_REASON = 120;
export const NOT_SAVED = 'Not saved. Check your connection and try again.';
export const ORDER_CHANGED = 'This order changed before your tap went through. It now shows the latest.';
export const GCASH_NUMBER = 'Enter the 11-digit GCash number, starting with 09';
export const REASON_ERROR = 'Give a reason (up to 120 characters)';
export const DECLINE_REASONS = ['Sold out', 'Too busy', 'Store closed', 'Not picked up'];

/** Orders that aren't finished yet. */
export const CURRENT = ['sent', 'confirmed', 'preparing', 'ready'];
const STATUSES = [...CURRENT, 'pickedUp', 'declined', 'cancelled'];
const PAYMENTS = ['due', 'checking', 'received', 'rejected'];

const LETTERS = 'ABCDEFGHJKLMNPQRSTUVWXYZ'; // no I or O

/** The code a customer shows at the counter ("C614"): FNV-1a over the id. */
export function pickupCode(id) {
  let h = 0x811c9dc5;
  for (let i = 0; i < id.length; i++) { // UTF-16 code units, like Dart
    h ^= id.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return LETTERS[h % 24] + String(Math.floor(h / 24) % 1000).padStart(3, '0');
}

const isMap = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const str = (v) => (typeof v === 'string' ? v : '');
const strOrNull = (v) => (typeof v === 'string' ? v : null);
const int = (v) => (typeof v === 'number' && Number.isFinite(v) ? Math.trunc(v) : 0);
const time = (v) => (v && typeof v.toDate === 'function' ? v.toDate() : null);
/** A count: a whole number, 0 when missing, not a number or below 0. */
const count = (v) => Math.max(0, int(v));

function options(value) {
  if (!Array.isArray(value)) return [];
  return value
    .filter((x) => isMap(x) && typeof x.group === 'string' && typeof x.name === 'string')
    .map((x) => ({ group: x.group, name: x.name, price: int(x.price) }));
}

function item(value) {
  if (!isMap(value) || typeof value.name !== 'string' || typeof value.qty !== 'number') return null;
  const size = value.size;
  return {
    name: value.name,
    qty: Math.trunc(value.qty),
    unitPrice: int(value.unitPrice),
    lineTotal: int(value.lineTotal),
    note: str(value.note),
    size: isMap(size) && typeof size.name === 'string' ? { name: size.name, price: int(size.price) } : null,
    choices: options(value.choices),
    addons: options(value.addons),
  };
}

/** The card's first line: "P034 · Ana Santos", or just "P034" when there is no name. */
export function cardTitle(o) {
  const name = o.customerName.trim();
  return name ? `${o.code} · ${name}` : o.code;
}

/** Reads an order document; never throws. No `payment` reads as due, an unknown status as sent. */
export function orderOf(id, data) {
  const d = isMap(data) ? data : {};
  const customer = isMap(d.customer) ? d.customer : {};
  const pickup = isMap(d.pickup) ? d.pickup : {};
  const payment = isMap(d.payment) ? d.payment : null;
  const items = Array.isArray(d.items) ? d.items.map(item).filter(Boolean) : [];
  const chat = isMap(d.chat) ? d.chat : {};
  return {
    id,
    uid: str(d.uid),
    storeId: str(d.storeId),
    storeName: str(d.storeName),
    customerName: str(customer.name),
    customerPhone: str(customer.phone),
    items,
    total: int(d.total),
    asap: pickup.asap === true,
    pickupAt: time(pickup.at) ?? new Date(0),
    status: STATUSES.includes(d.status) ? d.status : 'sent',
    payment: payment && PAYMENTS.includes(payment.state) ? payment.state : 'due',
    paymentRef: payment ? strOrNull(payment.ref) : null,
    paymentNote: payment ? strOrNull(payment.note) : null,
    reason: strOrNull(d.reason),
    createdAt: time(d.createdAt),
    updatedAt: time(d.updatedAt),
    code: pickupCode(id),
    itemCount: items.reduce((n, i) => n + i.qty, 0),
    chatCount: count(chat.count),
    customerUnread: count(chat.customerUnread),
    storeUnread: count(chat.storeUnread),
  };
}

export const isCurrent = (order) => CURRENT.includes(order.status);

/** The steps an order's chat is open in: from payment confirmed until it's picked up. */
export const CHAT_OPEN = ['confirmed', 'preparing', 'ready'];
export const chatOpen = (order) => CHAT_OPEN.includes(order.status);
/** The chat can be opened: it's open, or it has closed with messages in it. */
export const hasChat = (order) => chatOpen(order) || order.chatCount > 0;

/** Plain values, lists, maps and dates, compared by what they hold. */
function same(a, b) {
  if (a === b) return true;
  if (a instanceof Date || b instanceof Date) {
    return a instanceof Date && b instanceof Date && a.getTime() === b.getTime();
  }
  if (Array.isArray(a) || Array.isArray(b)) {
    return Array.isArray(a) && Array.isArray(b) && a.length === b.length && a.every((x, i) => same(x, b[i]));
  }
  if (isMap(a) && isMap(b)) {
    const keys = Object.keys(a);
    return keys.length === Object.keys(b).length && keys.every((k) => same(a[k], b[k]));
  }
  return false;
}

const CHAT_COUNTS = ['chatCount', 'customerUnread', 'storeUnread'];

/**
 * Two readings of an order (orderOf) that differ at most in the chat's
 * counts: a message, or its read mark. The order panel then leaves all but
 * the chat as drawn.
 */
export function sameButChat(a, b) {
  if (!a || !b) return false;
  const rest = (o) => Object.fromEntries(Object.entries(o).filter(([k]) => !CHAT_COUNTS.includes(k)));
  return same(rest(a), rest(b));
}

/** A receipt the store hasn't checked yet. */
export const receiptWaiting = (o) => o.status === 'sent' && o.payment === 'checking';
/** The store should look at it: a receipt waiting, or messages it hasn't read. */
export const needsLook = (o) => receiptWaiting(o) || o.storeUnread > 0;

const LATER_CHIPS = {
  confirmed: 'Payment confirmed',
  preparing: 'Preparing',
  ready: 'Ready for pickup',
  pickedUp: 'Picked up',
  declined: 'Declined',
  cancelled: 'Cancelled',
};

/** The status as the store's board shows it: a receipt waiting is "Check payment". */
export function storeChip(order) {
  if (order.status !== 'sent') return LATER_CHIPS[order.status];
  if (order.payment === 'checking') return 'Check payment';
  if (order.payment === 'rejected') return 'Payment not found';
  return 'Waiting for payment';
}

// Manila is always UTC+8, no daylight saving. A "wall" date holds Manila's
// clock in its UTC fields.
const OFFSET = 8 * 60 * 60 * 1000;
const DAY = 24 * 60 * 60 * 1000;
const wall = (at) => new Date(at.getTime() + OFFSET);
const wallDay = (at) => Math.floor(wall(at).getTime() / DAY);

/** The instant today began in Manila. */
export const manilaMidnight = (now) => new Date(wallDay(now) * DAY - OFFSET);

const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

function dayLabel(at, now) {
  const diff = wallDay(at) - wallDay(now);
  if (diff === 0) return 'Today';
  if (diff === 1) return 'Tomorrow';
  const w = wall(at);
  return `${WEEKDAYS[w.getUTCDay()]} ${w.getUTCDate()} ${MONTHS[w.getUTCMonth()]}`;
}

/** "2:30 PM", in Manila time. */
function timeLabel(at) {
  const w = wall(at);
  const hour = w.getUTCHours();
  const minute = String(w.getUTCMinutes()).padStart(2, '0');
  return `${hour % 12 === 0 ? 12 : hour % 12}:${minute} ${hour < 12 ? 'AM' : 'PM'}`;
}

/** A pickup time in a list: "2:30 PM" today, else "Tomorrow · 2:30 PM" or "Fri 18 Dec · 2:30 PM". */
export function pickupShort(at, now) {
  const day = dayLabel(at, now);
  return day === 'Today' ? timeLabel(at) : `${day} · ${timeLabel(at)}`;
}

/** "As soon as possible · about 2:45 PM" or "Tue 16 Dec · 2:30 PM". */
export function pickupLong(order, now) {
  return order.asap
    ? `As soon as possible · about ${timeLabel(order.pickupAt)}`
    : `${dayLabel(order.pickupAt, now)} · ${timeLabel(order.pickupAt)}`;
}

const bySoonestPickup = (a, b) => (a.pickupAt - b.pickupAt) || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
const byLatestChange = (a, b) => (b.updatedAt - a.updatedAt) || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);

/** The board: New, To prepare, Preparing, Ready, Done today; filtered by pickup code. */
export function boardSections(orders, midnight, query) {
  const q = String(query ?? '').replace(/\s/g, '').toUpperCase();
  const shown = orders.filter((o) => o.code.startsWith(q));
  const at = (status) => shown.filter((o) => o.status === status).sort(bySoonestPickup);
  return [
    { title: 'New', orders: at('sent') },
    { title: 'To prepare', orders: at('confirmed') },
    { title: 'Preparing', orders: at('preparing') },
    { title: 'Ready', orders: at('ready') },
    {
      title: 'Done today',
      orders: shown.filter((o) => !isCurrent(o) && o.updatedAt && o.updatedAt >= midnight).sort(byLatestChange),
    },
  ];
}

/** Trimmed and at most MAX_REASON characters, never splitting an emoji; null when empty. */
export function clipReason(text) {
  const trimmed = String(text ?? '').trim();
  if (!trimmed) return null;
  if (trimmed.length <= MAX_REASON) return trimmed;
  let end = MAX_REASON;
  const last = trimmed.charCodeAt(end - 1);
  if (last >= 0xd800 && last <= 0xdbff) end--;
  return trimmed.slice(0, end);
}

function mustClip(text) {
  const clipped = clipReason(text);
  if (clipped === null) throw new Error(REASON_ERROR);
  return clipped;
}

const withRef = (o, payment) => (o.paymentRef != null ? { ...payment, ref: o.paymentRef } : payment);

// The changes each tap makes. changeOrder adds `updatedAt`.
export const confirmPaymentChange = (o) => ({ status: 'confirmed', payment: withRef(o, { state: 'received' }) });
export const rejectPaymentChange = (o, note) => ({
  payment: { ...withRef(o, { state: 'rejected' }), note: mustClip(note) },
});
export const startPreparingChange = () => ({ status: 'preparing' });
export const readyChange = () => ({ status: 'ready' });
export const pickedUpChange = () => ({ status: 'pickedUp' });
export const declineChange = (reason) => ({ status: 'declined', reason: mustClip(reason) });

/** What the store can do next with this order, as the app's order screen offers it. */
export function nextStep(order) {
  if (!isCurrent(order)) return { waiting: null, forward: null, canReject: false, canDecline: false };
  const checking = order.status === 'sent' && order.payment === 'checking';
  let waiting = null;
  if (order.status === 'sent' && order.payment === 'rejected') {
    waiting = 'Waiting for the customer to send the receipt again.';
  } else if (order.status === 'sent' && !checking) {
    waiting = "Waiting for the customer's payment.";
  }
  let forward = null;
  if (checking) forward = { label: 'Payment received', change: confirmPaymentChange(order) };
  else if (order.status === 'confirmed') forward = { label: 'Start preparing', change: startPreparingChange() };
  else if (order.status === 'preparing') forward = { label: 'Ready for pickup', change: readyChange() };
  else if (order.status === 'ready') forward = { label: 'Picked up', change: pickedUpChange() };
  return { waiting, forward, canReject: checking, canDecline: true };
}

/**
 * Which receipt the order has. It changes only while the order is sent (a
 * receipt sent again after "Payment not found"), so any change then loads it
 * again; once the store has moved the order on, the rules freeze it, so status
 * steps don't download it again. As the app's receiptKey.
 */
export const receiptKey = (o) => (o.status === 'sent'
  ? `${o.id}/${o.payment}/${o.updatedAt?.getTime() ?? ''}`
  : `${o.id}/settled`);

/** Nobody else has moved the order since it was seen. */
export const stillAsSeen = (seen, current) => current.status === seen.status && current.payment === seen.payment;

/** Every order in a and b once, by id; an id in both keeps a's copy. */
export function mergeOrders(a, b) {
  const ids = new Set(a.map((o) => o.id));
  return [...a, ...b.filter((o) => !ids.has(o.id))];
}

/**
 * A new order arrived, a receipt came in, or the customer wrote in a chat,
 * since `seen` (id → {status, payment, storeUnread}). Reading messages
 * doesn't ring. Never on the first list (seen null).
 */
export function shouldRing(seen, orders) {
  if (!seen) return false;
  return orders.some((o) => {
    const before = seen.get(o.id);
    if (!before) return o.status === 'sent';
    return (o.payment === 'checking' && before.payment !== 'checking')
      || o.storeUnread > (before.storeUnread ?? 0);
  });
}

const escapeRegExp = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/**
 * A choice in words: "50% sugar", "Oat milk"; just the choice when it already
 * names its group ("No ice", not "No ice ice"). As the app's choiceLabel.
 */
export function choiceLabel(c) {
  const name = String(c.name ?? '');
  const group = String(c.group ?? '').trim().toLowerCase();
  const named = group.split(/\s+/).filter(Boolean)
    .some((w) => new RegExp(`(^|[^a-z])${escapeRegExp(w)}($|[^a-z])`).test(name.toLowerCase()));
  return named || !group ? name : `${name} ${group}`;
}

/** "2 × Latte · Large · Oat milk · + Extra shot". */
export function itemLine(item) {
  const parts = [`${item.qty} × ${item.name}`];
  if (item.size) parts.push(item.size.name);
  for (const c of item.choices) parts.push(choiceLabel(c));
  for (const a of item.addons) parts.push(`+ ${a.name}`);
  return parts.join(' · ');
}

export const pesos = (n) => `₱${Number(n).toLocaleString('en-PH')}`;
export const itemCount = (n) => (n === 1 ? '1 item' : `${n} items`);
