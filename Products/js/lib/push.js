// Order notifications on the website: the rules that need no browser.
// js/store/push.js uses them with the browser's own parts.

const ORDER_ID = /^[A-Za-z0-9_-]{1,128}$/;

/** The order a notification was clicked for: `?order=` in the address, or null. */
export function orderFromUrl(search) {
  const id = new URLSearchParams(search ?? '').get('order');
  return id !== null && ORDER_ID.test(id) ? id : null;
}

export const BLOCKED_TEXT = "Notifications are blocked. Allow them for this site in the browser's settings.";

/**
 * What the notifications button does now: 'hidden' (can't, not set up, or
 * already on), 'offer' (ask, or register again when allowed but not saved),
 * 'blocked' (the browser said no; only its settings can undo that).
 */
export function buttonState({ supported, configured, permission, registered }) {
  if (!supported || !configured) return 'hidden';
  if (permission === 'denied') return 'blocked';
  if (permission === 'granted' && registered) return 'hidden';
  return 'offer';
}

/** Whether the notifications can work at all: the web push key and the server's address are both set. */
export const pushConfigured = (vapidKey, notifyServer) => Boolean(vapidKey) && Boolean(notifyServer);

/**
 * Whether a notification that arrives while /store is open should still be
 * shown: only a store notification about another store than the one open
 * (the open store's own board rings and shows it already).
 */
export function showWhileOpen(data, currentStoreId) {
  if (!data || data.side !== 'store') return false;
  if (typeof data.orderId !== 'string' || data.orderId === '') return false;
  if (typeof data.storeId !== 'string' || data.storeId === '') return false;
  return data.storeId !== currentStoreId;
}

const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/**
 * Tells the notification server an order changed. One retry after 3 seconds;
 * never throws, never fails the order change. With no server address (before
 * the first deploy) it does nothing. `wait` is for tests.
 */
export async function notifyOrder(fetchFn, url, idToken, orderId, wait = pause) {
  if (!url) return;
  const send = async () => {
    const res = await fetchFn(`${url}/api/notify`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${idToken}` },
      body: JSON.stringify({ orderId }),
    });
    return res?.ok === true;
  };
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      if (await send()) return;
    } catch (err) {
      console.warn('Could not tell the notification server', err);
    }
    if (attempt === 0) await wait(3000);
  }
}
