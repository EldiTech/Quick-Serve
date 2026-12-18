// The chat on one order, inside the order panel: the messages between the
// customer and the store, live, and a box to write in while the order is
// Payment confirmed, Preparing or Ready for pickup. Afterwards the messages
// stay and the box goes. A port of the app's lib/chat/order_chat_screen.dart.

import {
  collection, doc, limit, onSnapshot, orderBy, query, runTransaction, serverTimestamp, updateDoc,
} from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-firestore.js';
import { orderOf, chatOpen, pickupShort } from '../lib/orders.js';
import {
  CHAT_CLOSED, CHAT_EMPTY, CHAT_LOAD_ERROR, CHAT_LOADING, CHAT_NOT_SENT, SENDING, STORE_QUICK_REPLIES,
  chatBump, chatCounter, chatPartner, chatReadChange, chatText, closedChatLine, closePending, failedState, messageOf,
  readMarkDue, withPending,
} from '../lib/chat.js';
import { h, show, icon } from '../lib/dom.js';
import { withDeadline } from '../lib/deadline.js';

const TIMEOUT_MS = 15_000;
/** Within this of the bottom, a new message scrolls the list to show it. */
const NEAR_BOTTOM_PX = 40;

/**
 * Sends one message from the store, in one transaction that re-reads the
 * order. Writes nothing when the message is already saved (a retry of a send
 * that got through) or when the chat has closed (Error(CHAT_CLOSED)); else
 * saves the message and moves the order's chat counts. Error(CHAT_NOT_SENT)
 * when it couldn't be sent. If it finishes after the time limit,
 * onLate(ok, closed) says how it went.
 */
export async function sendChat(db, orderId, { id, uid, text }, onLate) {
  const orderRef = doc(db, 'orders', orderId);
  const messageRef = doc(db, 'orders', orderId, 'messages', id);
  let closed;
  try {
    closed = await withDeadline(runTransaction(db, async (tx) => {
      const saved = await tx.get(messageRef);
      const snap = await tx.get(orderRef);
      if (saved.exists()) return false;
      const order = snap.exists() ? orderOf(snap.id, snap.data()) : null;
      if (!order || !chatOpen(order)) return true;
      tx.set(messageRef, { from: 'store', uid, text, createdAt: serverTimestamp() });
      tx.update(orderRef, chatBump(order, 'store', id));
      return false;
    }), TIMEOUT_MS, onLate);
  } catch (err) {
    console.error('Chat message not sent', err);
    throw new Error(CHAT_NOT_SENT);
  }
  if (closed) throw new Error(CHAT_CLOSED);
}

/** The chat's ties to the database; the screenshot tool passes its own. */
function firestoreChat(db, orderId) {
  return {
    newId: () => doc(collection(db, 'orders', orderId, 'messages')).id,
    listen: (heard, failed) => onSnapshot(
      query(collection(db, 'orders', orderId, 'messages'), orderBy('createdAt', 'desc'), limit(200)),
      (snap) => heard(snap.docs.map((d) => messageOf(d.id, d.data())).reverse()),
      failed,
    ),
    send: (message, onLate) => sendChat(db, orderId, message, onLate),
    markRead: (seenCount) => updateDoc(doc(db, 'orders', orderId), chatReadChange('store', seenCount)),
  };
}

/**
 * The chat for order `orderId`. Returns its element, update(order) for every
 * change to the order (which opens and closes the chat, and marks it read),
 * and stop().
 */
export function mountChat(ctx, orderId, io = firestoreChat(ctx.db, orderId)) {
  let order = null;
  let saved = null;     // oldest first; null until the messages arrive
  let failed = false;   // the messages couldn't be loaded
  let marked = null;    // the message count last marked read
  let stopped = false;
  let stopListening = null;
  const pending = [];   // written here, until saved: {id, text, state: sending | sent | failed | closed}
  const shown = new Map(); // message id -> its list item, kept so redraws don't re-announce it

  const title = h('h3', { class: 'chat__title', id: 'chat-title' }, icon('chat'), h('span', {}));
  const loading = h('p', { class: 'chat__note', role: 'status' }, CHAT_LOADING);
  const empty = h('p', { class: 'chat__note', hidden: true }, CHAT_EMPTY);
  const problem = h('div', { class: 'chat__problem', hidden: true },
    h('p', {}, CHAT_LOAD_ERROR),
    h('button', { class: 'btn btn--secondary btn--sm', type: 'button', onclick: () => listen() },
      icon('refresh'), h('span', { class: 'btn__label' }, 'Try again')));
  // Only new messages are read out; a time or "Sending…" changing isn't,
  // and neither is the list filling up when it first loads (see listen).
  const list = h('ol', {
    class: 'chat__list', role: 'log', 'aria-live': 'off', 'aria-relevant': 'additions',
    'aria-labelledby': 'chat-title', hidden: true,
  });

  const input = h('textarea', {
    class: 'input chat__input', rows: 2, placeholder: 'Message', 'aria-label': 'Message',
    autocomplete: 'off', enterkeyhint: 'send',
  });
  const send = h('button', { class: 'btn btn--primary chat__send', type: 'button', 'aria-label': 'Send', disabled: true },
    h('span', { class: 'btn__label' }, 'Send'));
  const counter = h('p', { class: 'chat__count', hidden: true });
  const compose = h('div', { class: 'chat__compose', hidden: true },
    h('div', { class: 'chat__quick' }, STORE_QUICK_REPLIES.map((reply) => h('button', {
      class: 'chat__pick', type: 'button', onclick: () => write(reply),
    }, reply))),
    h('div', { class: 'chat__row' }, input, send),
    counter);
  const closedLine = h('p', { class: 'chat__closed', hidden: true });

  const el = h('section', { class: 'chat', 'aria-labelledby': 'chat-title' },
    title, loading, problem, list, empty, compose, closedLine);

  input.addEventListener('input', typed);
  // Enter sends; Shift+Enter starts a new line. Not while an input method
  // is still putting a word together.
  input.addEventListener('keydown', (e) => {
    if (e.key !== 'Enter' || e.shiftKey || e.isComposing) return;
    e.preventDefault();
    sendTyped();
  });
  send.addEventListener('click', sendTyped);

  listen();

  // ---------------------------------------------------------------- data

  function listen() {
    stopListening?.();
    failed = false;
    saved = null;
    list.setAttribute('aria-live', 'off');
    draw();
    stopListening = io.listen((messages) => {
      if (stopped) return;
      if (saved === null) setTimeout(() => list.setAttribute('aria-live', 'polite'), 500);
      saved = messages;
      const ids = new Set(messages.map((m) => m.id));
      for (let i = pending.length - 1; i >= 0; i--) if (ids.has(pending[i].id)) pending.splice(i, 1);
      failed = false;
      draw();
    }, (err) => {
      console.error('Chat failed to load', err);
      if (stopped) return;
      failed = true;
      draw();
    });
  }

  function typed() {
    const { label, over } = chatCounter(input.value);
    send.disabled = chatText(input.value) === null;
    counter.textContent = label;
    counter.classList.toggle('chat__count--over', over);
    show(counter, label !== '');
  }

  function sendTyped() {
    const text = chatText(input.value);
    if (text === null) return;
    input.value = '';
    typed();
    write(text);
    input.focus();
  }

  function write(text) {
    const message = { id: io.newId(), text, state: 'sending' };
    pending.push(message);
    deliver(message, true);
  }

  function deliver(message, toBottom = false) {
    message.state = 'sending';
    draw(toBottom);
    // A send that lands after "Not sent" corrects it.
    const late = (ok, closed) => {
      if (!ok || stopped) return;
      message.state = closed ? 'closed' : 'sent';
      draw();
    };
    io.send({ id: message.id, uid: ctx.user?.uid ?? '', text: message.text }, late).then(
      () => { message.state = 'sent'; },
      (err) => { message.state = failedState(err, order !== null && chatOpen(order)); },
    ).finally(() => { if (!stopped) draw(); });
  }

  function markRead() {
    if (!order || !readMarkDue(order, marked, document.visibilityState !== 'hidden')) return;
    marked = order.chatCount;
    Promise.resolve(io.markRead(order.chatCount)).catch((err) => console.error('Chat not marked read', err));
  }

  // ---------------------------------------------------------------- drawing

  function draw(toBottom = false) {
    if (stopped) return;
    show(problem, failed);
    show(loading, !failed && saved === null);
    const items = failed || saved === null ? [] : withPending(saved, pending);
    show(list, items.length > 0);
    show(empty, !failed && saved !== null && items.length === 0 && order !== null && chatOpen(order));

    const wasNear = list.scrollHeight - list.scrollTop - list.clientHeight < NEAR_BOTTOM_PX;
    const firstFill = shown.size === 0;
    const now = new Date();
    const keep = new Set();
    let before = list.firstChild;
    for (const m of items) {
      keep.add(m.id);
      let item = shown.get(m.id);
      if (!item) {
        item = messageItem(m);
        shown.set(m.id, item);
      }
      setMeta(item, m, now);
      if (item.li !== before) list.insertBefore(item.li, before);
      before = item.li.nextSibling;
    }
    for (const [id, item] of shown) {
      if (!keep.has(id)) { item.li.remove(); shown.delete(id); }
    }
    if (items.length && (toBottom || firstFill || wasNear)) list.scrollTop = list.scrollHeight;
  }

  /** A message's list item; what's under it (time, Sending…) is set by setMeta. */
  function messageItem(m) {
    const mine = m.state !== undefined || m.from === 'store';
    const meta = h('p', { class: 'chat__meta' });
    const who = h('span', { class: 'sr-only' }, mine ? 'You: ' : `${chatPartner(order ?? orderOf(orderId, {}))}: `);
    const li = h('li', { class: `chat__msg chat__msg--${mine ? 'mine' : 'theirs'}`, 'data-id': m.id },
      h('p', { class: 'chat__bubble' }, who, m.text), meta);
    return { li, meta, key: null };
  }

  function setMeta(item, m, now) {
    const label = m.state === undefined
      ? (m.sentAt ? pickupShort(m.sentAt, now) : '')
      : { sending: SENDING, sent: pickupShort(now, now), failed: CHAT_NOT_SENT, closed: CHAT_CLOSED }[m.state];
    const key = `${m.state ?? 'saved'}|${label}`;
    if (item.key === key) return;
    item.key = key;
    item.meta.className = `chat__meta${m.state === 'failed' || m.state === 'closed' ? ' chat__meta--bad' : ''}`;
    if (m.state === 'failed') {
      // Kept focusable across redraws: the same button until the state moves on.
      item.meta.replaceChildren(h('button', {
        class: 'chat__retry', type: 'button',
        // The button goes as the message is sent again: keep the keyboard in the chat.
        onclick: () => { deliver(m); if (!compose.hidden) input.focus(); },
      },
        icon('refresh'), h('span', {}, CHAT_NOT_SENT)));
    } else {
      item.meta.replaceChildren(label);
    }
  }

  // Back in sight (another tab was showing): mark what came in meanwhile.
  document.addEventListener('visibilitychange', markRead);

  return {
    el,
    update(next) {
      order = next;
      title.lastChild.textContent = `Chat with ${chatPartner(next)}`;
      const open = chatOpen(next);
      show(compose, open);
      closedLine.textContent = closedChatLine(next.status);
      show(closedLine, !open);
      if (!open) closePending(pending);
      markRead();
      draw();
    },
    stop() {
      stopped = true;
      document.removeEventListener('visibilitychange', markRead);
      stopListening?.();
    },
  };
}
