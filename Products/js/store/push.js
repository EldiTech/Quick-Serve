// Order notifications for the store owner's browser: the "Turn on
// notifications" button, the browser's permission, and telling the
// notification server which browser to send to (POST /api/devices).
// The rules that need no browser are in ../lib/push.js. Nothing here may
// disturb the board: every failure is logged and the page carries on.

import { vapidKey, notifyServer } from '../firebase/firebase-public.js';
import { buttonState, pushConfigured, showWhileOpen, BLOCKED_TEXT } from '../lib/push.js';
import { h, show, icon } from '../lib/dom.js';

const MESSAGING = 'https://www.gstatic.com/firebasejs/11.10.0/firebase-messaging.js';
const WORKER = '/firebase-messaging-sw.js';
const UNREGISTER_MS = 5000;

let sdk = null;          // the loaded messaging module, once needed
let current = null;      // {messaging, token, uid} of this browser's registration
let working = Promise.resolve(); // register / unregister, one at a time
let stopListening = null; // unsubscribes the open-page message listener
let openCtx = null;       // the store page the listener belongs to

const loadSdk = () => (sdk ??= import(MESSAGING));

const basicSupport = () => typeof window !== 'undefined'
  && 'Notification' in window && 'serviceWorker' in navigator && 'PushManager' in window;

async function fullSupport() {
  if (!basicSupport()) return false;
  try {
    return await (await loadSdk()).isSupported();
  } catch (err) {
    console.warn('Notifications are not available here', err);
    return false;
  }
}

async function call(ctx, method, body) {
  if (!notifyServer) return; // before the first deploy nothing is sent anywhere
  const idToken = await ctx.auth.currentUser.getIdToken();
  const res = await fetch(`${notifyServer}/api/devices`, {
    method,
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${idToken}` },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`devices ${method} answered ${res.status}`);
}

/** Gets this browser's push token and saves it for the signed-in account. */
async function register(ctx) {
  const uid = ctx.auth.currentUser?.uid;
  if (!uid) throw new Error('not signed in');
  const { getMessaging, getToken } = await loadSdk();
  const { getApp } = await import('https://www.gstatic.com/firebasejs/11.10.0/firebase-app.js');
  const messaging = getMessaging(getApp());
  const registration = await navigator.serviceWorker.register(WORKER);
  const token = await getToken(messaging, { vapidKey, serviceWorkerRegistration: registration });
  if (!token) throw new Error('no push token');
  // Saved already for this account: nothing to send again.
  if (!(current && current.token === token && current.uid === uid)) {
    await call(ctx, 'POST', { token, platform: 'web' });
  }
  current = { messaging, token, uid };
  openCtx = ctx;
  if (!stopListening) {
    // While this page is open Firebase leaves the messages to the page: the
    // open store's own board already rings, but another store of the same
    // owner would be missed, so show those through the worker.
    try {
      const { onMessage } = await loadSdk();
      stopListening = onMessage(messaging, (payload) => showOther(payload, registration));
    } catch (err) {
      console.warn('Could not listen for notifications while the page is open', err);
    }
  }
}

function showOther(payload, registration) {
  const data = payload?.data;
  if (!openCtx || !showWhileOpen(data, openCtx.storeId)) return;
  const note = payload.notification || {};
  registration.showNotification(note.title || 'New order', {
    body: note.body || '',
    tag: `${data.orderId}-store`,
    icon: '/img/quickserve_mark.png',
    data: { orderId: data.orderId },
  }).catch((err) => console.warn('Could not show a notification', err));
}

/**
 * Starts the notifications button for this store. `host` is the board's tool
 * row, where "Turn on order sound" is. `onOrder(id)` is called when the
 * service worker says a notification for that order was tapped. Returns {stop()}.
 */
export function mountPush(ctx, host, onOrder) {
  let stopped = false;
  let registered = false;
  const button = h('button', { class: 'btn btn--secondary', type: 'button', hidden: true },
    icon('bell'), h('span', { class: 'btn__label' }, 'Turn on notifications'));
  const blocked = h('p', { class: 'field__hint', hidden: true }, BLOCKED_TEXT);
  host?.append(button, blocked);

  const draw = (supported) => {
    if (stopped) return;
    const state = buttonState({
      supported,
      configured: pushConfigured(vapidKey, notifyServer),
      permission: supported ? Notification.permission : 'default',
      registered,
    });
    show(button, state === 'offer');
    show(blocked, state === 'blocked');
  };

  const enqueue = (job) => {
    const run = working.then(job);
    working = run.catch(() => {});
    return run;
  };

  async function turnOn() {
    button.disabled = true;
    try {
      if (Notification.permission !== 'granted') await Notification.requestPermission();
      if (Notification.permission === 'granted') {
        await enqueue(() => register(ctx));
        registered = true;
      }
    } catch (err) {
      console.error('Could not turn on notifications', err);
    } finally {
      button.disabled = false;
      draw(true);
    }
  }
  button.addEventListener('click', turnOn);

  (async () => {
    if (!pushConfigured(vapidKey, notifyServer) || !(await fullSupport())) return; // hidden: nothing to offer
    if (Notification.permission === 'granted') {
      // Allowed before: save this browser for the signed-in account again.
      try {
        await enqueue(() => register(ctx));
        registered = true;
      } catch (err) {
        console.error('Could not save this browser for notifications', err);
      }
    }
    draw(true);
  })();

  // The worker tells an open tab which order a clicked notification was for.
  const onWorkerMessage = (event) => {
    const orderId = event.data?.orderId;
    if (typeof orderId === 'string') onOrder?.(orderId);
  };
  if (basicSupport()) navigator.serviceWorker.addEventListener('message', onWorkerMessage);

  return {
    stop() {
      stopped = true;
      if (basicSupport()) navigator.serviceWorker.removeEventListener('message', onWorkerMessage);
      button.remove();
      blocked.remove();
    },
  };
}

/**
 * Takes this browser off the signed-in account's notifications, before
 * signing out, so the next person to sign in here doesn't get them. Never
 * throws and never takes longer than 5 seconds.
 */
export async function unregisterPush(ctx) {
  let timer;
  const giveUp = new Promise((resolve) => { timer = setTimeout(resolve, UNREGISTER_MS); });
  const work = (async () => {
    await working.catch(() => {});
    if (!current || !ctx.auth.currentUser) return;
    const { messaging, token } = current;
    current = null; // the next sign-in registers the fresh token
    stopListening?.();
    stopListening = null;
    try {
      await call(ctx, 'DELETE', { token });
    } finally {
      // Whether or not the server heard, drop this browser's token so the
      // account that is leaving can't be notified here.
      await (await loadSdk()).deleteToken(messaging);
    }
  })().catch((err) => console.warn('Could not turn off notifications for this browser', err));
  await Promise.race([work, giveUp]);
  clearTimeout(timer);
}
