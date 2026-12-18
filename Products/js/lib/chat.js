/**
 * The chat on an order, between its customer and its store: its words and
 * rules, the same as the app's (lib/order/chat_message.dart). No Firebase
 * here, so the tests can load it.
 */

/** The longest message, in UTF-16 code units (what the rules count). */
export const MAX_CHAT = 500;

/** Under a message that didn't reach the server. Tapping it sends it again. */
export const CHAT_NOT_SENT = 'Not sent. Tap to try again.';
/** Under a message sent after the chat had closed. It can't be sent. */
export const CHAT_CLOSED = 'Not sent: this chat has closed.';
/** Under a message on its way. */
export const SENDING = 'Sending…';
export const CHAT_EMPTY = 'No messages yet. Write one below.';
export const CHAT_LOAD_ERROR = "Couldn't load the chat. Check your connection.";
export const CHAT_LOADING = 'Loading the chat…';
/** One tap sends one of these. */
export const STORE_QUICK_REPLIES = ['Almost ready', 'Running a little late', 'One item is sold out. Is a swap okay?'];

/**
 * The count under the box to write in: only near the limit ("451/500"), and
 * whether the text is over it (Send is off then).
 */
export function chatCounter(raw) {
  const n = String(raw ?? '').trim().length;
  return { label: n > MAX_CHAT - 50 ? `${n}/${MAX_CHAT}` : '', over: n > MAX_CHAT };
}

/** `raw` as it would be sent: trimmed. Null when blank or too long; such a message is never cut short. */
export function chatText(raw) {
  const text = String(raw ?? '').trim();
  return text && text.length <= MAX_CHAT ? text : null;
}

/** Reads a message document; never throws. A `from` other than 'store' reads as the customer. */
export function messageOf(id, data) {
  const d = data !== null && typeof data === 'object' ? data : {};
  return {
    id,
    from: d.from === 'store' ? 'store' : 'customer',
    uid: typeof d.uid === 'string' ? d.uid : '',
    text: typeof d.text === 'string' ? d.text : '',
    sentAt: d.createdAt && typeof d.createdAt.toDate === 'function' ? d.createdAt.toDate() : null,
  };
}

/** "1 new message", "3 new messages". */
export const unreadLabel = (n) => (n === 1 ? '1 new message' : `${n} new messages`);

/** Why nobody can write in the chat of an order at `status`; '' while it's open. */
export function closedChatLine(status) {
  switch (status) {
    case 'pickedUp': return 'This chat closed when the order was picked up.';
    case 'declined': return 'This chat closed when the order was declined.';
    case 'cancelled': return 'This chat closed when the order was cancelled.';
    case 'sent': return 'This chat opens once the payment is confirmed.';
    default: return '';
  }
}

/** Who the store is talking to: the customer by name, or "the customer". */
export function chatPartner(order) {
  return order.customerName.trim() || 'the customer';
}

/**
 * What message `id` from `from` changes on the order, as field paths: one
 * more message, one more unread for the other side, and `id` as the last
 * message. Written in the same transaction as the message: the rules check
 * that every count matches the one message it names.
 */
export function chatBump(order, from, id) {
  return from === 'store'
    ? { 'chat.count': order.chatCount + 1, 'chat.customerUnread': order.customerUnread + 1, 'chat.last': id }
    : { 'chat.count': order.chatCount + 1, 'chat.storeUnread': order.storeUnread + 1, 'chat.last': id };
}

/**
 * `side` has read the chat, having seen `seenCount` messages: its unread
 * count goes back to 0. The count goes with it, unchanged, so a mark that
 * lands after a newer message (sent offline, say) would lower it and is
 * refused, leaving the newer message unread.
 */
export const chatReadChange = (side, seenCount) => (side === 'store'
  ? { 'chat.storeUnread': 0, 'chat.count': seenCount }
  : { 'chat.customerUnread': 0, 'chat.count': seenCount });

/**
 * The saved messages, then each one written here ({id, text, state}) that
 * isn't saved yet, in the order they were sent. Once a message's saved copy
 * arrives, that copy is the one shown.
 */
export function withPending(saved, pending) {
  const ids = new Set(saved.map((m) => m.id));
  return [...saved, ...pending.filter((p) => !ids.has(p.id))];
}

/**
 * What a message whose send failed with `err` shows: 'closed' ("Not sent:
 * this chat has closed.", no retry) when the chat said so or is now closed
 * (`open` false: refused because it closed while the message was on its
 * way), else 'failed' ("Not sent. Tap to try again.").
 */
export const failedState = (err, open) => (err?.message === CHAT_CLOSED || !open ? 'closed' : 'failed');

/** The chat has closed: messages that didn't go out can't be tried again. */
export function closePending(pending) {
  for (const m of pending) if (m.state === 'failed') m.state = 'closed';
}

/**
 * The store should mark the chat read: the page is in sight (`visible`; not
 * a background tab), it has unread messages, and this message count hasn't
 * been marked yet (`lastMarked`). One mark per new
 * message, even when a mark doesn't take, so marks never loop.
 */
export const readMarkDue = (order, lastMarked, visible = true) =>
  visible && order.storeUnread > 0 && order.chatCount !== lastMarked;
