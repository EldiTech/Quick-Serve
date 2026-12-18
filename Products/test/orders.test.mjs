import { test } from 'node:test';
import assert from 'node:assert/strict';
import * as o from '../js/lib/orders.js';

const at = (iso) => ({ toDate: () => new Date(iso) });
const order = (id, data = {}) => o.orderOf(id, {
  storeId: 's', storeName: 'Drip & Co', customer: { name: 'Ana Santos', phone: '09171234567' },
  items: [{ name: 'Latte', qty: 2, unitPrice: 120, lineTotal: 240 }], total: 240,
  pickup: { asap: false, at: at('2026-12-14T06:30:00Z') }, status: 'sent', ...data,
});

test('pickup codes match the app', () => {
  assert.equal(o.pickupCode('o1'), 'P034');
  assert.equal(o.pickupCode('o23'), 'P083');
  assert.equal(o.pickupCode('abc'), 'M680');
  assert.equal(o.pickupCode('Xq9vK2mPz1LwR7tY8uNb'), 'Y306');
});

test('an old order with no payment and an unknown status reads as sent and due', () => {
  const x = o.orderOf('o1', { status: 'weird' });
  assert.equal(x.status, 'sent');
  assert.equal(x.payment, 'due');
  assert.equal(x.updatedAt, null);
  assert.equal(x.itemCount, 0);
});

test('store chips', () => {
  assert.equal(o.storeChip(order('a')), 'Waiting for payment');
  assert.equal(o.storeChip(order('a', { payment: { state: 'checking' } })), 'Check payment');
  assert.equal(o.storeChip(order('a', { payment: { state: 'rejected', note: 'x' } })), 'Payment not found');
  assert.equal(o.storeChip(order('a', { status: 'confirmed' })), 'Payment confirmed');
  assert.equal(o.storeChip(order('a', { status: 'ready' })), 'Ready for pickup');
  assert.equal(o.storeChip(order('a', { status: 'declined' })), 'Declined');
});

test('Manila midnight and pickup labels', () => {
  const now = new Date('2026-12-14T02:00:00Z'); // 10:00 AM Manila
  assert.equal(o.manilaMidnight(now).toISOString(), '2026-12-13T16:00:00.000Z');
  assert.equal(o.pickupShort(new Date('2026-12-14T06:30:00Z'), now), '2:30 PM');
  assert.equal(o.pickupShort(new Date('2026-12-15T02:00:00Z'), now), 'Tomorrow · 10:00 AM');
  assert.equal(o.pickupShort(new Date('2026-12-18T04:00:00Z'), now), 'Fri 18 Dec · 12:00 PM');
});

test('board sections: by status, soonest pickup first; Done today since midnight, latest first', () => {
  const midnight = new Date('2026-12-13T16:00:00Z');
  const list = [
    order('late', { pickup: { asap: false, at: at('2026-12-14T09:00:00Z') } }),
    order('soon', { pickup: { asap: false, at: at('2026-12-14T03:00:00Z') } }),
    order('prep', { status: 'preparing' }),
    order('done1', { status: 'pickedUp', updatedAt: at('2026-12-14T01:00:00Z') }),
    order('done2', { status: 'declined', updatedAt: at('2026-12-14T03:00:00Z') }),
    order('yesterday', { status: 'pickedUp', updatedAt: at('2026-12-13T10:00:00Z') }),
    order('nostamp', { status: 'cancelled' }),
  ];
  const s = o.boardSections(list, midnight, '');
  assert.deepEqual(s.map((x) => x.title), ['New', 'To prepare', 'Preparing', 'Ready', 'Done today']);
  assert.deepEqual(s[0].orders.map((x) => x.id), ['soon', 'late']);
  assert.deepEqual(s[2].orders.map((x) => x.id), ['prep']);
  assert.deepEqual(s[4].orders.map((x) => x.id), ['done2', 'done1']);
});

test('search ignores case and spaces', () => {
  const s = o.boardSections([order('o1')], new Date(0), ' p 0 ');
  assert.deepEqual(s[0].orders.map((x) => x.id), ['o1']); // P034
  assert.equal(o.boardSections([order('o1')], new Date(0), 'Q').every((x) => x.orders.length === 0), true);
});

test('next step for each state', () => {
  assert.deepEqual(o.nextStep(order('a')), { waiting: "Waiting for the customer's payment.", forward: null, canReject: false, canDecline: true });
  const checking = o.nextStep(order('a', { payment: { state: 'checking', ref: '123' } }));
  assert.equal(checking.forward.label, 'Payment received');
  assert.deepEqual(checking.forward.change, { status: 'confirmed', payment: { state: 'received', ref: '123' } });
  assert.equal(checking.canReject, true);
  assert.equal(o.nextStep(order('a', { payment: { state: 'rejected' } })).waiting, 'Waiting for the customer to send the receipt again.');
  assert.deepEqual(o.nextStep(order('a', { status: 'confirmed' })).forward, { label: 'Start preparing', change: { status: 'preparing' } });
  assert.deepEqual(o.nextStep(order('a', { status: 'preparing' })).forward, { label: 'Ready for pickup', change: { status: 'ready' } });
  assert.deepEqual(o.nextStep(order('a', { status: 'ready' })).forward, { label: 'Picked up', change: { status: 'pickedUp' } });
  assert.deepEqual(o.nextStep(order('a', { status: 'pickedUp' })), { waiting: null, forward: null, canReject: false, canDecline: false });
});

test('reasons are trimmed, capped at 120, and never split an emoji', () => {
  assert.equal(o.clipReason('   '), null);
  assert.equal(o.clipReason('  Too busy '), 'Too busy');
  assert.equal(o.clipReason('a'.repeat(200)).length, 120);
  assert.equal(o.clipReason('a'.repeat(119) + '😀').length, 119);
  assert.deepEqual(o.declineChange(' Sold out '), { status: 'declined', reason: 'Sold out' });
  assert.deepEqual(o.rejectPaymentChange(order('a', { payment: { state: 'checking' } }), 'No match'),
    { payment: { state: 'rejected', note: 'No match' } });
});

test('still as seen, merge, ring', () => {
  const a = order('a', { payment: { state: 'checking' } });
  assert.equal(o.stillAsSeen(a, order('a', { payment: { state: 'checking' } })), true);
  assert.equal(o.stillAsSeen(a, order('a', { status: 'cancelled', payment: { state: 'checking' } })), false);
  assert.deepEqual(o.mergeOrders([order('a')], [order('a'), order('b')]).map((x) => x.id), ['a', 'b']);
  assert.equal(o.shouldRing(null, [order('a')]), false);                 // first list never rings
  const seen = new Map([['a', { status: 'sent', payment: 'due' }]]);
  assert.equal(o.shouldRing(seen, [order('a')]), false);
  assert.equal(o.shouldRing(seen, [order('a'), order('b')]), true);       // a new order
  assert.equal(o.shouldRing(seen, [a]), true);                            // a receipt came in
  assert.equal(o.shouldRing(seen, [order('c', { status: 'pickedUp' })]), false);
});

test('item lines and money', () => {
  const it = o.orderOf('x', { items: [{ name: 'Latte', qty: 2, size: { name: 'Large', price: 20 },
    choices: [{ group: 'Milk', name: 'Oat', price: 0 }], addons: [{ group: 'Add-ons', name: 'Extra shot', price: 30 }],
    note: 'less ice', lineTotal: 340 }] }).items[0];
  assert.equal(o.itemLine(it), '2 × Latte · Large · Oat milk · + Extra shot');
  assert.equal(o.pesos(1240), '₱1,240');
  assert.equal(o.itemCount(1), '1 item');
  assert.equal(o.itemCount(3), '3 items');
});

test('a choice names its group, unless it already does (as the app words it)', () => {
  assert.equal(o.choiceLabel({ group: 'Sugar', name: '50%' }), '50% sugar');
  assert.equal(o.choiceLabel({ group: 'Ice', name: 'No ice' }), 'No ice');
  assert.equal(o.choiceLabel({ group: 'Sugar level', name: 'Less Sugar' }), 'Less Sugar');
  assert.equal(o.choiceLabel({ group: 'Ice', name: 'Juice' }), 'Juice ice');
  assert.equal(o.choiceLabel({ group: '', name: 'Hot' }), 'Hot');
});

test('a card shows the code and name, or just the code when there is no name', () => {
  assert.equal(o.cardTitle(order('o1')), 'P034 · Ana Santos');
  assert.equal(o.cardTitle(order('o1', { customer: { name: '   ', phone: '' } })), 'P034');
  assert.equal(o.cardTitle(o.orderOf('o1', {})), 'P034');
});

test('the receipt is loaded again while the order is sent, not for later status steps', () => {
  const sent = (state, iso) => order('o1', { payment: { state }, updatedAt: at(iso) });
  // A receipt sent again after "Payment not found": a new key each time.
  const first = o.receiptKey(sent('checking', '2026-12-14T01:00:00Z'));
  const again = o.receiptKey(sent('checking', '2026-12-14T01:05:00Z'));
  assert.notEqual(first, again);
  // Paid and moving along: the receipt can't change, so one key.
  const paid = (status, iso) => order('o1', { status, payment: { state: 'received' }, updatedAt: at(iso) });
  assert.equal(o.receiptKey(paid('confirmed', '2026-12-14T01:10:00Z')), o.receiptKey(paid('ready', '2026-12-14T01:30:00Z')));
  assert.notEqual(o.receiptKey(paid('ready', '2026-12-14T01:30:00Z')), first);
});

test('orderOf reads chat counts; an old order has none', () => {
  const x = order('a', { chat: { count: 2, storeUnread: 1 } });
  assert.deepEqual([x.chatCount, x.customerUnread, x.storeUnread], [2, 0, 1]);
  const old = order('b');
  assert.deepEqual([old.chatCount, old.customerUnread, old.storeUnread], [0, 0, 0]);
  const bad = order('c', { chat: { count: -3, customerUnread: 'x', storeUnread: 2.7 } });
  assert.deepEqual([bad.chatCount, bad.customerUnread, bad.storeUnread], [0, 0, 2]);
  assert.equal(order('d', { chat: 'many' }).chatCount, 0);
});

test('the chat is open from payment confirmed to ready; after, it shows only with messages', () => {
  assert.deepEqual(o.CHAT_OPEN, ['confirmed', 'preparing', 'ready']);
  assert.equal(o.chatOpen(order('a', { status: 'ready' })), true);
  assert.equal(o.chatOpen(order('a', { status: 'pickedUp' })), false);
  assert.equal(o.chatOpen(order('a')), false);
  assert.equal(o.hasChat(order('a', { status: 'confirmed' })), true);
  assert.equal(o.hasChat(order('a', { status: 'pickedUp', chat: { count: 2 } })), true);
  assert.equal(o.hasChat(order('a', { status: 'pickedUp' })), false);
  assert.equal(o.hasChat(order('a')), false);
});

test('a rise in unread messages rings; reading them does not', () => {
  const seen = new Map([['a', { status: 'confirmed', payment: 'received', storeUnread: 0 }]]);
  assert.equal(o.shouldRing(seen, [order('a', { status: 'confirmed', chat: { storeUnread: 1 } })]), true);
  const read = new Map([['a', { status: 'confirmed', payment: 'received', storeUnread: 1 }]]);
  assert.equal(o.shouldRing(read, [order('a', { status: 'confirmed', chat: { storeUnread: 0 } })]), false);
  // An entry from before the chat existed counts as none unread.
  const old = new Map([['a', { status: 'confirmed', payment: 'received' }]]);
  assert.equal(o.shouldRing(old, [order('a', { status: 'confirmed', chat: { storeUnread: 1 } })]), true);
});

test('needsLook: a receipt waiting or an unread chat', () => {
  assert.equal(o.needsLook(order('a', { payment: { state: 'checking' } })), true);
  assert.equal(o.needsLook(order('a', {
    status: 'preparing', payment: { state: 'received' }, chat: { count: 1, storeUnread: 1 },
  })), true);
  assert.equal(o.needsLook(order('a', {
    status: 'preparing', payment: { state: 'received' }, chat: { count: 1 },
  })), false);
  assert.equal(o.needsLook(order('a')), false);
});

test('an order that changed only in its chat counts is the same for the panel', () => {
  const paid = { status: 'ready', payment: { state: 'received', ref: '1234567890123' } };
  const a = order('o1', { ...paid, chat: { count: 1, storeUnread: 1, last: 'm1' } });
  assert.equal(o.sameButChat(a, order('o1', { ...paid, chat: { count: 2, customerUnread: 1, last: 'm2' } })), true);
  assert.equal(o.sameButChat(a, order('o1', { ...paid, status: 'pickedUp' })), false);
  assert.equal(o.sameButChat(a, order('o1', { ...paid, payment: { state: 'received', ref: '999' } })), false);
  assert.equal(o.sameButChat(a, order('o1', {
    ...paid, items: [{ name: 'Latte', qty: 3, unitPrice: 120, lineTotal: 360 }],
  })), false);
  assert.equal(o.sameButChat(a, order('o1', { ...paid, pickup: { asap: false, at: at('2026-12-14T07:00:00Z') } })), false);
  assert.equal(o.sameButChat(null, a), false);
});
