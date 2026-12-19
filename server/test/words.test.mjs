import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pickupWords, messageFor } from '../lib/words.js';

const now = Date.UTC(2026, 11, 15, 2, 0); // Tue 15 Dec 2026 10:00 Manila
const at = (d, h, m) => Date.UTC(2026, 11, d, h, m);

test('pickupWords', () => {
  assert.equal(pickupWords({ asap: true, atMs: null }, now), 'Pickup as soon as possible');
  assert.equal(pickupWords({ asap: true, atMs: at(15, 6, 30) }, now), 'Pickup as soon as possible');
  assert.equal(pickupWords({ asap: false, atMs: at(15, 6, 30) }, now), 'Pickup 2:30 PM');
  assert.equal(pickupWords({ asap: false, atMs: at(16, 6, 30) }, now), 'Pickup tomorrow 2:30 PM');
  assert.equal(pickupWords({ asap: false, atMs: at(22, 6, 30) }, now), 'Pickup Tue 22 Dec 2:30 PM');
  assert.equal(pickupWords({ asap: false, atMs: null }, now), '');
});

test('pickupWords uses Manila time across midnight, 12 AM and 12 PM', () => {
  // 17:00 UTC on the 15th is 01:00 on the 16th in Manila: tomorrow.
  assert.equal(pickupWords({ asap: false, atMs: at(15, 17, 0) }, now), 'Pickup tomorrow 1:00 AM');
  assert.equal(pickupWords({ asap: false, atMs: at(15, 16, 5) }, now), 'Pickup tomorrow 12:05 AM');
  assert.equal(pickupWords({ asap: false, atMs: at(15, 4, 0) }, now), 'Pickup 12:00 PM');
  // 'now' late evening Manila (23:30 on 15th = 15:30 UTC): 06:30 UTC next day is still tomorrow.
  assert.equal(pickupWords({ asap: false, atMs: at(16, 6, 30) }, at(15, 15, 30)), 'Pickup tomorrow 2:30 PM');
});

const order = {
  id: 'order1', storeName: 'Drip & Co', customerName: 'Ana S.', total: 186, itemCount: 3,
  payment: { state: 'due', note: '' }, reason: '',
  pickup: { asap: false, atMs: at(15, 6, 30) },
};

test('placed', () => {
  assert.deepEqual(messageFor('placed', order, now), {
    title: 'New order · C614', body: 'Ana S. · 3 items · ₱186 · Pickup 2:30 PM',
  });
});

test('receipt', () => {
  assert.deepEqual(messageFor('receipt', order, now), {
    title: 'Check payment · C614', body: 'Ana S. sent a GCash receipt for ₱186',
  });
});

test('cancelled: the GCash sentence only when a receipt was sent', () => {
  assert.deepEqual(messageFor('cancelled', order, now), {
    title: 'Order cancelled · C614', body: 'Ana S. cancelled.',
  });
  for (const state of ['checking', 'received', 'rejected']) {
    assert.deepEqual(messageFor('cancelled', { ...order, payment: { state, note: '' } }, now), {
      title: 'Order cancelled · C614', body: 'Ana S. cancelled. Send their payment back by GCash.',
    });
  }
});

test('confirmed', () => {
  assert.deepEqual(messageFor('confirmed', order, now), {
    title: 'Drip & Co confirmed your payment', body: 'C614 · Pickup 2:30 PM',
  });
});

test('rejected', () => {
  const o = { ...order, payment: { state: 'rejected', note: 'No match' } };
  assert.deepEqual(messageFor('rejected', o, now), {
    title: "Drip & Co couldn't find your payment", body: '"No match". Send the receipt again.',
  });
});

test('ready', () => {
  assert.deepEqual(messageFor('ready', order, now), {
    title: 'Your order is ready!', body: 'Show C614 at the Drip & Co counter.',
  });
});

test('declined', () => {
  assert.deepEqual(messageFor('declined', { ...order, reason: 'Sold out' }, now), {
    title: 'Drip & Co declined your order',
    body: `"Sold out". If you paid, they'll send it back by GCash.`,
  });
});

test('a 120-character reason is cut with an ellipsis at 100', () => {
  const reason = 'x'.repeat(120);
  const { body } = messageFor('declined', { ...order, reason }, now);
  assert.ok(body.length <= 178, `body is ${body.length}`);
  assert.ok(body.startsWith(`"${'x'.repeat(99)}…"`));
  const r = messageFor('rejected', { ...order, payment: { state: 'rejected', note: reason } }, now);
  assert.ok(r.body.startsWith(`"${'x'.repeat(99)}…"`));
});

test('a reason of exactly 100 characters is not cut', () => {
  const { body } = messageFor('declined', { ...order, reason: 'y'.repeat(100) }, now);
  assert.ok(body.startsWith(`"${'y'.repeat(100)}"`));
});

test('long names are cut at 40', () => {
  const long = 'n'.repeat(60);
  const p = messageFor('placed', { ...order, customerName: long }, now);
  assert.ok(p.body.startsWith(`${'n'.repeat(39)}… · `));
  const d = messageFor('declined', { ...order, storeName: long }, now);
  assert.equal(d.title, `${'n'.repeat(39)}… declined your order`);
});

test('an empty store name reads as "The store" / "the store", never a leading space', () => {
  for (const storeName of ['', '   ', undefined]) {
    const o = { ...order, storeName };
    assert.equal(messageFor('confirmed', o, now).title, 'The store confirmed your payment');
    assert.equal(messageFor('rejected', o, now).title, "The store couldn't find your payment");
    assert.equal(messageFor('declined', o, now).title, 'The store declined your order');
    assert.equal(messageFor('ready', o, now).body, 'Show C614 at the store counter.');
  }
});

test('missing parts are dropped', () => {
  const noName = messageFor('placed', { ...order, customerName: '' }, now);
  assert.deepEqual(noName, { title: 'New order · C614', body: '3 items · ₱186 · Pickup 2:30 PM' });
  const noPickup = messageFor('placed', { ...order, pickup: { asap: false, atMs: null } }, now);
  assert.equal(noPickup.body, 'Ana S. · 3 items · ₱186');
  const confirmed = messageFor('confirmed', { ...order, pickup: { asap: false, atMs: null } }, now);
  assert.equal(confirmed.body, 'C614');
});

test('an empty customer name still reads well in receipt and cancelled', () => {
  const o = { ...order, customerName: '  ' };
  assert.equal(messageFor('receipt', o, now).body, 'A customer sent a GCash receipt for ₱186');
  assert.equal(messageFor('cancelled', o, now).body, 'A customer cancelled.');
});

test('an unknown event throws', () => {
  assert.throws(() => messageFor('nope', order, now));
});
