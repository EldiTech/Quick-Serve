import { test } from 'node:test';
import assert from 'node:assert/strict';
import * as c from '../js/lib/chat.js';
import { orderOf } from '../js/lib/orders.js';

test('chatText trims; refuses blank and over 500 UTF-16 units', () => {
  assert.equal(c.chatText('  hi  '), 'hi');
  assert.equal(c.chatText('   '), null);
  assert.equal(c.chatText('a'.repeat(501)), null);
  assert.equal(c.chatText('a'.repeat(500)).length, 500);
  assert.equal(c.chatText('😀'.repeat(250)).length, 500);
  assert.equal(c.chatText('😀'.repeat(251)), null);
  assert.equal(c.MAX_CHAT, 500);
});

test('a message reads safely', () => {
  const at = { toDate: () => new Date('2026-12-15T06:41:00Z') };
  assert.deepEqual(c.messageOf('m1', { from: 'store', uid: 'u', text: 'Hi', createdAt: at }),
    { id: 'm1', from: 'store', uid: 'u', text: 'Hi', sentAt: new Date('2026-12-15T06:41:00Z') });
  assert.deepEqual(c.messageOf('m2', { from: 'robot', text: 3 }),
    { id: 'm2', from: 'customer', uid: '', text: '', sentAt: null });
  assert.deepEqual(c.messageOf('m3', null),
    { id: 'm3', from: 'customer', uid: '', text: '', sentAt: null });
});

test('the words', () => {
  assert.equal(c.unreadLabel(1), '1 new message');
  assert.equal(c.unreadLabel(4), '4 new messages');
  assert.equal(c.closedChatLine('pickedUp'), 'This chat closed when the order was picked up.');
  assert.equal(c.closedChatLine('declined'), 'This chat closed when the order was declined.');
  assert.equal(c.closedChatLine('cancelled'), 'This chat closed when the order was cancelled.');
  assert.equal(c.closedChatLine('sent'), 'This chat opens once the payment is confirmed.');
  assert.equal(c.closedChatLine('preparing'), '');
  assert.equal(c.chatPartner(orderOf('o1', { customer: { name: ' ' } })), 'the customer');
  assert.equal(c.chatPartner(orderOf('o1', { customer: { name: ' Ana Santos ' } })), 'Ana Santos');
  assert.equal(c.CHAT_NOT_SENT, 'Not sent. Tap to try again.');
  assert.equal(c.CHAT_CLOSED, 'Not sent: this chat has closed.');
  assert.equal(c.SENDING, 'Sending…');
  assert.equal(c.CHAT_EMPTY, 'No messages yet. Write one below.');
  assert.equal(c.CHAT_LOAD_ERROR, "Couldn't load the chat. Check your connection.");
  assert.equal(c.CHAT_LOADING, 'Loading the chat…');
  assert.deepEqual(c.STORE_QUICK_REPLIES,
    ['Almost ready', 'Running a little late', 'One item is sold out. Is a swap okay?']);
});

test('a message moves count and the other side\'s unread, and names itself as the last message', () => {
  const o = orderOf('o1', { status: 'ready', chat: { count: 2, customerUnread: 1 } });
  assert.deepEqual(c.chatBump(o, 'store', 'm3'),
    { 'chat.count': 3, 'chat.customerUnread': 2, 'chat.last': 'm3' });
  assert.deepEqual(c.chatBump(o, 'customer', 'm3'),
    { 'chat.count': 3, 'chat.storeUnread': 1, 'chat.last': 'm3' });
});

test('a read mark zeroes your own unread and carries the message count it saw', () => {
  assert.deepEqual(c.chatReadChange('store', 4), { 'chat.storeUnread': 0, 'chat.count': 4 });
  assert.deepEqual(c.chatReadChange('customer', 4), { 'chat.customerUnread': 0, 'chat.count': 4 });
});

test('pending messages show after the saved ones until saved', () => {
  const saved = [{ id: 'm1', text: 'Hi' }];
  const pending = [{ id: 'm1', text: 'Hi', state: 'sending' }, { id: 'm2', text: 'Yo', state: 'failed' }];
  assert.deepEqual(c.withPending(saved, pending).map((m) => m.id), ['m1', 'm2']);
  assert.equal(c.withPending(saved, pending)[1].state, 'failed');
  assert.equal(c.withPending(saved, pending)[0].state, undefined);
});

test('a read mark is due once per new message, even when one fails to take', () => {
  const o = (count, storeUnread) => orderOf('o1', { status: 'ready', chat: { count, storeUnread } });
  assert.equal(c.readMarkDue(o(2, 1), null), true);
  assert.equal(c.readMarkDue(o(2, 1), 2), false); // tried at this count already
  assert.equal(c.readMarkDue(o(3, 2), 2), true); // a new message
  assert.equal(c.readMarkDue(o(3, 0), null), false); // all read
});

test('the counter shows near the limit, and says when the text is over it', () => {
  assert.deepEqual(c.chatCounter('a'.repeat(450)), { label: '', over: false });
  assert.deepEqual(c.chatCounter('a'.repeat(451)), { label: '451/500', over: false });
  assert.deepEqual(c.chatCounter(` ${'a'.repeat(501)} `), { label: '501/500', over: true });
});

test('a send that fails says the chat has closed when it has, with no retry', () => {
  assert.equal(c.failedState(new Error(c.CHAT_CLOSED), true), 'closed');
  assert.equal(c.failedState(new Error(c.CHAT_NOT_SENT), true), 'failed');
  // Refused because the chat closed while it was on its way.
  assert.equal(c.failedState(new Error(c.CHAT_NOT_SENT), false), 'closed');
});

test('when the chat closes, Not sent messages say it has closed', () => {
  const pending = [{ id: 'm1', state: 'failed' }, { id: 'm2', state: 'sending' }, { id: 'm3', state: 'sent' }];
  c.closePending(pending);
  assert.deepEqual(pending.map((m) => m.state), ['closed', 'sending', 'sent']);
});

test('a read mark waits while the page is out of sight', () => {
  const o = orderOf('o1', { status: 'ready', chat: { count: 2, storeUnread: 1 } });
  assert.equal(c.readMarkDue(o, null, false), false);
  assert.equal(c.readMarkDue(o, null, true), true);
});
