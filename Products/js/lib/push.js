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

const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/**
 * Tells the notification server an order changed. One retry after 3 seconds;
 * never throws, never fails the order change. `wait` is for tests.
 */
export async function notifyOrder(fetchFn, url, idToken, orderId, wait = pause) {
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
