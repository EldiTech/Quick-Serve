import { test } from 'node:test';
import assert from 'node:assert/strict';
import { eventFor } from '../lib/events.js';

const ord = (o = {}) => ({
  status: 'sent', payment: { state: 'due', note: '' }, createdAtMs: 5, updatedAtMs: 5, ...o,
});

test('placed: sent, due, never changed since it was made', () => {
  assert.deepEqual(eventFor(ord({ status: 'sent', payment: { state: 'due' }, createdAtMs: 5, updatedAtMs: 5 })),
    { event: 'placed', to: 'store', askedBy: 'customer' });
  assert.equal(eventFor(ord({ status: 'sent', payment: { state: 'due' }, createdAtMs: 5, updatedAtMs: 9 })), null);
});

test('receipt: sent and checking', () => {
  assert.deepEqual(eventFor(ord({ payment: { state: 'checking' }, updatedAtMs: 9 })),
    { event: 'receipt', to: 'store', askedBy: 'customer' });
});

test('cancelled', () => {
  assert.deepEqual(eventFor(ord({ status: 'cancelled', updatedAtMs: 9 })),
    { event: 'cancelled', to: 'store', askedBy: 'customer' });
});

test('confirmed', () => {
  assert.deepEqual(eventFor(ord({ status: 'confirmed', payment: { state: 'received' } })),
    { event: 'confirmed', to: 'customer', askedBy: 'owner' });
});

test('rejected: sent with payment rejected', () => {
  assert.deepEqual(eventFor(ord({ payment: { state: 'rejected' }, updatedAtMs: 9 })),
    { event: 'rejected', to: 'customer', askedBy: 'owner' });
});

test('ready', () => {
  assert.deepEqual(eventFor(ord({ status: 'ready', payment: { state: 'received' } })),
    { event: 'ready', to: 'customer', askedBy: 'owner' });
});

test('declined', () => {
  assert.deepEqual(eventFor(ord({ status: 'declined' })),
    { event: 'declined', to: 'customer', askedBy: 'owner' });
});

test('no event for preparing, pickedUp, or sent with payment received', () => {
  assert.equal(eventFor(ord({ status: 'preparing' })), null);
  assert.equal(eventFor(ord({ status: 'pickedUp' })), null);
  assert.equal(eventFor(ord({ payment: { state: 'received' } })), null);
  assert.equal(eventFor(ord({ status: 'weird' })), null);
});
