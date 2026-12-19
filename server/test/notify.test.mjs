import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { notifyOrder } from '../lib/notify.js';
import { Forbidden, BadRequest } from '../lib/http.js';
import { deviceId } from '../lib/devices.js';
import { memoryStore, memorySender } from './memory.mjs';

const NOW = Date.UTC(2026, 11, 15, 2, 0);
const ts = (ms) => ({ toMillis: () => ms });
const orderDoc = (over = {}) => ({
  uid: 'cus', storeId: 'drip-and-co', storeName: 'Drip & Co',
  customer: { name: 'Mia' }, total: 250, items: [{ qty: 2 }],
  status: 'sent', payment: { state: 'due' },
  pickup: { asap: true },
  createdAt: ts(NOW - 60e3), updatedAt: ts(NOW - 60e3),
  ...over,
});
const dev = (uid, token, platform = 'android') => [deviceId(token), { uid, token, platform }];

let store;
let sender;
const seed = (orders = { order1: orderDoc() }) => {
  store = memoryStore({
    orders,
    members: { 'drip-and-co': ['own1', 'own2'] },
    devices: Object.fromEntries([
      dev('own1', 'tokO1'), dev('own2', 'tokO2', 'web'), dev('cus', 'tokC'),
    ]),
  });
  sender = memorySender();
};
beforeEach(() => seed());

const run = (uid, orderId = 'order1', nowMs = NOW) =>
  notifyOrder({ store, sender, uid, orderId, nowMs });

test('a placed order rings every owner device once', async () => {
  assert.deepEqual(await run('cus'), { sent: 2 });
  assert.deepEqual(await run('cus'), { sent: 0 });
  assert.equal(sender.calls.length, 1);
  assert.deepEqual(sender.calls[0].tokens.sort(), ['tokO1', 'tokO2']);
});

test('the customer asking for an event only the store may ask for is Forbidden', async () => {
  seed({ order1: orderDoc({ status: 'confirmed', updatedAt: ts(NOW - 1000) }) });
  await assert.rejects(run('cus'), Forbidden);
  assert.equal(sender.calls.length, 0);
  assert.equal(store.claims.size, 0);
});

test('a stranger is Forbidden', async () => {
  await assert.rejects(run('nobody'), Forbidden);
  assert.equal(sender.calls.length, 0);
});

test('an owner may ask for a customer event, and the customer gets it', async () => {
  seed({ order1: orderDoc({ status: 'ready', updatedAt: ts(NOW - 1000) }) });
  assert.deepEqual(await run('own1'), { sent: 1 });
  assert.deepEqual(sender.calls[0].tokens, ['tokC']);
});

test('older than 10 minutes sends nothing', async () => {
  seed({ order1: orderDoc({ createdAt: ts(NOW - 600e3 - 1), updatedAt: ts(NOW - 600e3 - 1) }) });
  assert.deepEqual(await run('cus'), { sent: 0 });
  assert.equal(store.claims.size, 0);
  seed({ order1: orderDoc({ createdAt: ts(NOW - 600e3), updatedAt: ts(NOW - 600e3) }) });
  assert.deepEqual(await run('cus'), { sent: 2 }); // exactly 10 minutes is still fresh
});

test('a receipt sent again after rejection notifies again', async () => {
  const first = orderDoc({ payment: { state: 'checking' }, updatedAt: ts(NOW - 5000) });
  seed({ order1: first });
  assert.deepEqual(await run('cus'), { sent: 2 });
  const second = orderDoc({ payment: { state: 'checking' }, updatedAt: ts(NOW - 1000) });
  store = memoryStore({
    orders: { order1: second },
    members: { 'drip-and-co': ['own1', 'own2'] },
    devices: Object.fromEntries([dev('own1', 'tokO1'), dev('own2', 'tokO2', 'web')]),
  });
  store.claims.add(`order1_receipt_${NOW - 5000}`);
  assert.deepEqual(await run('cus'), { sent: 2 });
  assert.ok(store.claims.has(`order1_receipt_${NOW - 1000}`));
});

test('preparing sends nothing and writes no claim', async () => {
  seed({ order1: orderDoc({ status: 'preparing', updatedAt: ts(NOW - 1000) }) });
  assert.deepEqual(await run('own1'), { sent: 0 });
  assert.equal(store.claims.size, 0);
  assert.equal(sender.calls.length, 0);
});

test('an owner who is also the customer gets the store message', async () => {
  seed({ order1: orderDoc({ uid: 'own1' }) });
  assert.deepEqual(await run('own1'), { sent: 2 });
  assert.ok(sender.calls[0].tokens.includes('tokO1'));
  assert.ok(sender.calls[0].tokens.includes('tokO2'));
});

test('the same token under two accounts is sent once', async () => {
  store.devices.set('extra', { uid: 'own2', token: 'tokO1', platform: 'android' });
  assert.deepEqual(await run('cus'), { sent: 2 });
  assert.deepEqual([...sender.calls[0].tokens].sort(), ['tokO1', 'tokO2']);
});

test('dead tokens are removed, other failures are kept', async () => {
  sender = memorySender({
    tokO1: { ok: false, code: 'messaging/registration-token-not-registered' },
    tokO2: { ok: false, code: 'messaging/internal-error' },
  });
  assert.deepEqual(await run('cus'), { sent: 0 });
  assert.equal(await store.deviceOwner(deviceId('tokO1')), null);
  assert.equal(await store.deviceOwner(deviceId('tokO2')), 'own2');
  seed({ order1: orderDoc({ status: 'ready', updatedAt: ts(NOW - 1000) }) });
  sender = memorySender({ tokC: { ok: false, code: 'messaging/invalid-registration-token' } });
  await run('own1');
  assert.equal(await store.deviceOwner(deviceId('tokC')), null);
});

test('message shape', async () => {
  await run('cus');
  const m = sender.calls[0].message;
  assert.deepEqual(m.data, { orderId: 'order1', storeId: 'drip-and-co', side: 'store', event: 'placed' });
  assert.equal(m.notification.title.startsWith('New order · '), true);
  assert.equal(m.android.priority, 'high');
  assert.equal(m.android.notification.channelId, 'store_orders');
  assert.equal(m.android.notification.tag, 'order1-store');
  assert.equal(m.webpush.fcmOptions.link, 'https://quick-serve-7ec9c.web.app/store?order=order1');
  assert.equal(m.webpush.notification.tag, 'order1-store');
  assert.equal(m.webpush.notification.icon, '/img/quickserve_mark.png');

  seed({ order1: orderDoc({ status: 'ready', updatedAt: ts(NOW - 1000) }) });
  await run('own1');
  const c = sender.calls[0].message;
  assert.equal(c.android.notification.channelId, 'order_updates');
  assert.equal(c.android.notification.tag, 'order1-customer');
  assert.equal(c.data.side, 'customer');
  assert.equal(c.webpush, undefined);
  assert.equal(c.notification.title, 'Your order is ready!');
});

test('a missing order sends nothing', async () => {
  assert.deepEqual(await run('cus', 'nope'), { sent: 0 });
});

test('no devices registered: claimed, sent 0, no sender call', async () => {
  store = memoryStore({ orders: { order1: orderDoc() }, members: { 'drip-and-co': ['own1'] } });
  assert.deepEqual(await run('cus'), { sent: 0 });
  assert.equal(sender.calls.length, 0);
});

test('api/notify.js: real methods check the order id and answer {sent}', async () => {
  const { methods } = await import('../api/notify.js');
  assert.deepEqual(Object.keys(methods), ['POST']);
  for (const bad of [undefined, '', 5, 'x'.repeat(129)]) {
    await assert.rejects(methods.POST({ deps: { store, sender }, uid: 'cus', body: { orderId: bad } }), BadRequest);
  }
  await assert.rejects(methods.POST({ deps: { store, sender }, uid: 'cus', body: null }), BadRequest);
  const out = await methods.POST({ deps: { store, sender }, uid: 'cus', body: { orderId: 'nope' } });
  assert.deepEqual(out, { status: 200, json: { sent: 0 } });
});

test('a send that throws releases the claim, so a retry sends', async () => {
  let first = true;
  const flaky = {
    calls: [],
    async send(tokens, message) {
      if (first) { first = false; throw new Error('fcm down'); }
      return memorySender().send.call(this, tokens, message);
    },
  };
  sender = flaky;
  await assert.rejects(run('cus'), /fcm down/);
  assert.equal(store.claims.size, 0);
  assert.deepEqual(await run('cus'), { sent: 2 });
  assert.equal(store.claims.size, 1);
});

test('a recipient lookup that throws releases the claim too', async () => {
  const realDevicesOf = store.devicesOf;
  store.devicesOf = async () => { throw new Error('firestore down'); };
  await assert.rejects(run('cus'), /firestore down/);
  assert.equal(store.claims.size, 0);
  store.devicesOf = realDevicesOf;
  assert.deepEqual(await run('cus'), { sent: 2 });
});

test('a failed dead-token delete is logged and the sent count still comes back', async () => {
  sender = memorySender({ tokO1: { ok: false, code: 'messaging/registration-token-not-registered' } });
  store.deleteDevice = async () => { throw new Error('delete failed'); };
  const logged = [];
  const orig = console.error; console.error = (...a) => logged.push(a);
  try {
    assert.deepEqual(await run('cus'), { sent: 1 });
  } finally { console.error = orig; }
  assert.equal(logged.length, 1);
});
