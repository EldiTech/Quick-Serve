// The website's notification rules (js/lib/push.js) and the service worker's
// copy of the public settings.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { orderFromUrl, buttonState, notifyOrder, pushConfigured, showWhileOpen } from '../js/lib/push.js';
import { firebaseConfig, vapidKey, notifyServer } from '../js/firebase/firebase-public.js';

const ok = { supported: true, configured: true };

test('orderFromUrl reads a clean order id and nothing else', () => {
  assert.equal(orderFromUrl('?order=abc123'), 'abc123');
  assert.equal(orderFromUrl('?x=1&order=A_b-9'), 'A_b-9');
  assert.equal(orderFromUrl('?order=../x'), null);
  assert.equal(orderFromUrl('?order='), null);
  assert.equal(orderFromUrl(''), null);
  assert.equal(orderFromUrl('?order=' + 'a'.repeat(128)), 'a'.repeat(128));
  assert.equal(orderFromUrl('?order=' + 'a'.repeat(129)), null);
});

test('buttonState: hidden, offer or blocked', () => {
  assert.equal(buttonState({ ...ok, supported: false, permission: 'default', registered: false }), 'hidden');
  assert.equal(buttonState({ ...ok, configured: false, permission: 'default', registered: false }), 'hidden');
  assert.equal(buttonState({ ...ok, permission: 'default', registered: false }), 'offer');
  assert.equal(buttonState({ ...ok, permission: 'denied', registered: false }), 'blocked');
  assert.equal(buttonState({ ...ok, permission: 'granted', registered: false }), 'offer'); // re-register
  assert.equal(buttonState({ ...ok, permission: 'granted', registered: true }), 'hidden');
});

test('notifyOrder sends the order with the bearer token, retries once, never throws', async () => {
  const calls = [];
  const fetchFn = async (url, init) => { calls.push({ url, init }); throw new Error('offline'); };
  const waits = [];
  await notifyOrder(fetchFn, 'https://x.test', 't', 'o1', (ms) => { waits.push(ms); return Promise.resolve(); });
  assert.equal(calls.length, 2);
  assert.deepEqual(waits, [3000]);
  assert.equal(calls[0].url, 'https://x.test/api/notify');
  assert.equal(calls[0].init.method, 'POST');
  assert.equal(calls[0].init.body, '{"orderId":"o1"}');
  assert.equal(calls[0].init.headers.Authorization, 'Bearer t');
});

test('notifyOrder stops after the first answer, and a bad answer counts as a failure', async () => {
  let n = 0;
  await notifyOrder(async () => { n++; return { ok: true }; }, 'https://x.test', 't', 'o1', () => Promise.resolve());
  assert.equal(n, 1);
  n = 0;
  await notifyOrder(async () => { n++; return { ok: n > 1 }; }, 'https://x.test', 't', 'o1', () => Promise.resolve());
  assert.equal(n, 2);
});

test('notifyOrder with no server address makes no request at all', async () => {
  let n = 0;
  await notifyOrder(async () => { n++; return { ok: true }; }, '', 't', 'o1', () => Promise.resolve());
  await notifyOrder(async () => { n++; return { ok: true }; }, undefined, 't', 'o1', () => Promise.resolve());
  assert.equal(n, 0);
});

test('notifications are configured only with both a vapid key and a server address', () => {
  assert.equal(pushConfigured('key', 'https://x.test'), true);
  assert.equal(pushConfigured('', 'https://x.test'), false);
  assert.equal(pushConfigured('key', ''), false);
  assert.equal(pushConfigured('', ''), false);
});

test('showWhileOpen: only a store notification for another store than the open one', () => {
  const data = (over) => ({ orderId: 'o1', storeId: 's1', side: 'store', event: 'placed', ...over });
  assert.equal(showWhileOpen(data(), 's1'), false); // the page rings for this one
  assert.equal(showWhileOpen(data(), 's2'), true);
  assert.equal(showWhileOpen(data({ storeId: 's9' }), 's1'), true);
  assert.equal(showWhileOpen(data({ side: 'customer' }), 's2'), false);
  assert.equal(showWhileOpen(data({ orderId: '' }), 's2'), false);
  assert.equal(showWhileOpen(data({ orderId: undefined }), 's2'), false);
  assert.equal(showWhileOpen(data({ storeId: '' }), 's2'), false);
  assert.equal(showWhileOpen(undefined, 's2'), false);
  assert.equal(showWhileOpen(null, 's2'), false);
});

test('the public push settings are set', () => {
  assert.equal(typeof vapidKey, 'string');
  // Empty until the first Vercel deploy: nothing is sent to an address nobody
  // here owns. After it, the address is a bare https origin.
  assert.match(notifyServer, /^(https:\/\/[^/]+)?$/);
});

test("the service worker's inlined settings match firebase-public.js", () => {
  const sw = readFileSync(fileURLToPath(new URL('../firebase-messaging-sw.js', import.meta.url)), 'utf8');
  for (const key of ['apiKey', 'appId', 'messagingSenderId', 'projectId']) {
    assert.ok(sw.includes(`${key}: '${firebaseConfig[key]}'`), `${key} differs in firebase-messaging-sw.js`);
  }
});
