import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pickupCode, pesos, itemCount, readOrder } from '../lib/orders.js';

const ts = (ms) => ({ toMillis: () => ms });

test('pickup code is the same FNV-1a as the app and website', () => {
  assert.equal(pickupCode('order1'), 'C614');
  assert.equal(pickupCode('order2'), 'R546');
});

test('pesos and itemCount', () => {
  assert.equal(pesos(1860), '₱1,860');
  assert.equal(pesos(186), '₱186');
  assert.equal(itemCount(1), '1 item');
  assert.equal(itemCount(3), '3 items');
});

test('readOrder fills in missing fields', () => {
  const o = readOrder('order1', { items: [{ qty: 2 }, { qty: 1 }], customer: { name: 'Ana S.' } });
  assert.equal(o.id, 'order1');
  assert.equal(o.itemCount, 3);
  assert.equal(o.customerName, 'Ana S.');
  assert.equal(o.payment.state, 'due');
  assert.equal(o.payment.note, '');
  assert.equal(o.reason, '');
  assert.equal(o.uid, '');
  assert.equal(o.storeId, '');
  assert.equal(o.storeName, '');
  assert.equal(o.total, 0);
  assert.equal(o.pickup.asap, false);
  assert.equal(o.pickup.atMs, null);
  assert.equal(o.createdAtMs, 0);
  assert.equal(o.updatedAtMs, 0);
});

test('readOrder reads a full order', () => {
  const o = readOrder('order1', {
    uid: 'u1', storeId: 's1', storeName: 'Drip & Co', customer: { name: 'Ana', phone: '09' },
    items: [{ qty: 3 }], total: 186, status: 'sent',
    pickup: { asap: true, at: ts(1000) }, payment: { state: 'rejected', note: 'No match' },
    reason: 'Sold out', createdAt: ts(5), updatedAt: ts(9),
  });
  assert.deepEqual(o, {
    id: 'order1', uid: 'u1', storeId: 's1', storeName: 'Drip & Co', customerName: 'Ana', total: 186,
    itemCount: 3, status: 'sent', payment: { state: 'rejected', note: 'No match' }, reason: 'Sold out',
    pickup: { asap: true, atMs: 1000 }, createdAtMs: 5, updatedAtMs: 9,
  });
});

test('readOrder never throws on odd data', () => {
  for (const data of [undefined, null, 'x', 5, [], { items: 'no', customer: 3, pickup: 1, payment: 'x' }]) {
    const o = readOrder('a', data);
    assert.equal(o.itemCount, 0);
    assert.equal(o.payment.state, 'due');
  }
  const o = readOrder('a', { items: [{ qty: -2 }, { qty: 'x' }, null, { qty: 2.9 }], total: 'x' });
  assert.equal(o.itemCount, 2);
  assert.equal(o.total, 0);
});
