// Orders as the server reads them. The pickup code, money and item words are
// copies of the website's Products/js/lib/orders.js (the server deploys alone,
// so it can't import them), with the same tests.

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

export const pesos = (n) => `₱${Number(n).toLocaleString('en-PH')}`;
export const itemCount = (n) => (n === 1 ? '1 item' : `${n} items`);

const PAYMENTS = ['due', 'checking', 'received', 'rejected'];

const isMap = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const str = (v) => (typeof v === 'string' ? v : '');
const int = (v) => (typeof v === 'number' && Number.isFinite(v) ? Math.trunc(v) : 0);
const millis = (v) => (v && typeof v.toMillis === 'function' ? v.toMillis() : null);

/**
 * Reads an order document (admin SDK timestamps) into what the words and
 * events need. Never throws; missing parts read as '' / 0 / due.
 */
export function readOrder(id, data) {
  const d = isMap(data) ? data : {};
  const customer = isMap(d.customer) ? d.customer : {};
  const pickup = isMap(d.pickup) ? d.pickup : {};
  const payment = isMap(d.payment) ? d.payment : {};
  const items = Array.isArray(d.items) ? d.items : [];
  return {
    id,
    uid: str(d.uid),
    storeId: str(d.storeId),
    storeName: str(d.storeName),
    customerName: str(customer.name),
    total: int(d.total),
    itemCount: items.reduce((n, i) => n + (isMap(i) ? Math.max(0, int(i.qty)) : 0), 0),
    status: str(d.status),
    payment: {
      state: PAYMENTS.includes(payment.state) ? payment.state : 'due',
      note: str(payment.note),
    },
    reason: str(d.reason),
    pickup: { asap: pickup.asap === true, atMs: millis(pickup.at) },
    createdAtMs: millis(d.createdAt) ?? 0,
    updatedAtMs: millis(d.updatedAt) ?? 0,
  };
}
