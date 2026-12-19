// One order, live, for the store: who it's for and when, what to make, the
// payment to check, and the next step. A port of the app's
// lib/store_side/store_order_screen.dart. Opens as a side panel (full screen
// on a phone) over the board.

import {
  doc, getDoc, onSnapshot, runTransaction, serverTimestamp,
} from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-firestore.js';
import {
  orderOf, nextStep, storeChip, clipReason, stillAsSeen, itemLine, pickupLong, pesos, receiptKey,
  rejectPaymentChange, declineChange, hasChat, sameButChat, DECLINE_REASONS, MAX_REASON,
  NOT_SAVED, ORDER_CHANGED, REASON_ERROR,
} from '../lib/orders.js';
import { formatPhone } from '../lib/owner-settings.js';
import { h, show, icon } from '../lib/dom.js';
import { withDeadline } from '../lib/deadline.js';
import { notifyOrder } from '../lib/push.js';
import { notifyServer } from '../firebase/firebase-public.js';
import { mountChat } from './chat.js';

const TIMEOUT_MS = 15_000;

/**
 * Moves the order, as the owner saw it, by `change`. Re-reads it in a
 * transaction and writes only if its status and payment are still what the
 * owner saw. Throws Error(ORDER_CHANGED) when someone moved it first, and
 * Error(NOT_SAVED) when it couldn't be saved. If it finishes after the time
 * limit, onLate(ok, moved) says how it went.
 */
export async function changeOrder(db, seen, change, onLate) {
  const ref = doc(db, 'orders', seen.id);
  let moved;
  try {
    moved = await withDeadline(runTransaction(db, async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists() || !stillAsSeen(seen, orderOf(snap.id, snap.data()))) return true;
      tx.update(ref, { ...change, updatedAt: serverTimestamp() });
      return false;
    }), TIMEOUT_MS, onLate);
  } catch (err) {
    console.error('Order not changed', err);
    throw new Error(NOT_SAVED);
  }
  if (moved) throw new Error(ORDER_CHANGED);
}

const CHIP_TONE = {
  'Check payment': 'chip--act', 'Payment not found': 'chip--bad', 'Ready for pickup': 'chip--ok',
  'Waiting for payment': 'chip--plain', 'Picked up': 'chip--plain', Declined: 'chip--plain', Cancelled: 'chip--plain',
};

let open = null; // the panel showing now: {close()}

/** Closes the order panel, if one is open. */
export function closeOrder() {
  open?.close();
}

/** Opens one order over the board. */
export function openOrder(orderId, ctx) {
  closeOrder();
  const { db } = ctx;
  let order = null;        // as last heard
  let busy = false;        // a change is on its way
  let message = null;      // the last change's error, shown under the buttons
  let attempts = 0;        // counts changes tried, so a late answer can tell it's the latest
  let shownReceipt = null; // which receipt is showing (receiptKey)
  let receiptUrl = null;
  let receiptBlob = null;  // kept so the large view can have its own copy
  let big = null;          // the large receipt, while it is open
  let receiptState = 'none'; // none | loading | shown | failed

  const code = h('span');
  const title = h('h2', { class: 'modal__title', id: 'order-title' }, 'Order ', code);
  const body = h('div', { class: 'modal__body order-panel__body' });
  // Every change to the order but its chat counts redraws `top` and
  // `rest`; the chat between them is drawn once and kept, so a half-typed reply, its focus and the
  // messages' scroll survive (each message changes the order's counts).
  const top = h('div', { class: 'order-panel__part' });
  const chatSlot = h('div', { class: 'order-panel__part' });
  const rest = h('div', { class: 'order-panel__part' });
  let chat = null; // mounted the first time the order has a chat
  const foot = h('footer', { class: 'modal__foot order-panel__foot' });
  const dialog = h('dialog', { class: 'modal order-panel', 'aria-labelledby': 'order-title' },
    h('header', { class: 'modal__head' }, title,
      h('button', { class: 'icon-btn', type: 'button', 'aria-label': 'Close', onclick: () => close() }, icon('close'))),
    body, foot);
  document.body.append(dialog);

  // A click on the dimmed board closes the panel.
  dialog.addEventListener('click', (e) => { if (e.target === dialog) close(); });
  dialog.addEventListener('close', () => close());

  const stop = onSnapshot(doc(db, 'orders', orderId), (snap) => {
    const next = snap.exists() ? orderOf(snap.id, snap.data()) : null;
    // Only the chat's counts moved (a message, or its read mark): the chat
    // takes them and the rest stays as drawn, so a click or the focus on a
    // button there isn't lost.
    const onlyChat = chat !== null && top.parentNode === body && sameButChat(order, next);
    order = next;
    if (!order) { problem("This order isn't there any more."); return; }
    if (onlyChat) { chat.update(order); return; }
    render();
  }, (err) => {
    console.error('Order failed to load', err);
    problem("Couldn't load this order. Check your connection.");
  });

  code.textContent = orderId ? orderOf(orderId, {}).code : '';
  body.replaceChildren(h('p', { class: 'owner-note', role: 'status' }, 'Loading the order…'));
  dialog.showModal();

  let closed = false;
  function close() {
    if (closed) return;
    closed = true;
    stop();
    chat?.stop();
    big?.close(); // releases its own picture
    if (receiptUrl) URL.revokeObjectURL(receiptUrl);
    if (dialog.open) dialog.close();
    dialog.remove();
    if (open?.close === close) open = null;
    // Back to the order's card (the board may have redrawn it).
    document.querySelector(`.order-card[data-id="${CSS.escape(orderId)}"]`)?.focus();
  }
  open = { close };

  function problem(text) {
    body.replaceChildren(h('div', { class: 'state-card order-panel__problem' },
      h('p', { class: 'state-card__title' }, text)));
    foot.replaceChildren();
  }

  // ---------------------------------------------------------------- receipt

  function loadReceipt() {
    const key = receiptKey(order);
    if (key === shownReceipt) return; // a failure waits for Try again
    shownReceipt = key;
    receiptState = 'loading';
    getDoc(doc(db, 'orders', order.id, 'files', 'receipt')).then((snap) => {
      if (closed || key !== shownReceipt) return;
      const data = snap.data();
      if (!data?.data) throw new Error('no receipt');
      if (receiptUrl) URL.revokeObjectURL(receiptUrl);
      receiptBlob = new Blob([data.data.toUint8Array()], { type: data.type || 'image/jpeg' });
      receiptUrl = URL.createObjectURL(receiptBlob);
      receiptState = 'shown';
      render();
    }).catch((err) => {
      if (closed || key !== shownReceipt) return;
      console.error('Receipt failed to load', err);
      receiptState = 'failed';
      render();
    });
  }

  function receipt() {
    if (receiptState === 'loading') return h('p', { class: 'receipt__note', role: 'status' }, 'Loading the receipt…');
    if (receiptState === 'failed') {
      return h('p', { class: 'receipt__note' }, "Couldn't load the receipt. ",
        h('button', { class: 'link', type: 'button', onclick: () => { shownReceipt = null; loadReceipt(); render(); } }, 'Try again'));
    }
    if (receiptState !== 'shown') return null;
    return h('button', { class: 'receipt', type: 'button', 'aria-label': 'GCash receipt. Click to see it large.', onclick: enlarge },
      h('img', { src: receiptUrl, alt: '', width: 160, height: 220 }));
  }

  // The large view has its own picture URL, so a new receipt arriving while
  // it is open can't blank it; it shows the new one when opened again.
  function enlarge() {
    if (!receiptBlob || big) return;
    const url = URL.createObjectURL(receiptBlob);
    const view = h('dialog', { class: 'modal receipt-big', 'aria-label': 'GCash receipt' },
      h('div', { class: 'receipt-big__picture' }, h('img', { src: url, alt: 'GCash receipt' })),
      h('footer', { class: 'modal__foot' }, h('div', { class: 'modal__actions' },
        h('button', { class: 'btn btn--primary', type: 'button', onclick: () => view.close() }, h('span', { class: 'btn__label' }, 'Close')))));
    view.addEventListener('click', (e) => { if (e.target === view) view.close(); });
    view.addEventListener('close', () => {
      URL.revokeObjectURL(url);
      view.remove();
      if (big === view) big = null;
    });
    big = view;
    document.body.append(view);
    view.showModal();
  }

  // ---------------------------------------------------------------- changes

  async function send(seen, change) {
    const attempt = ++attempts;
    busy = true;
    message = null;
    render();
    // A change that lands after "Not saved" corrects the message, unless a
    // newer change has been tried since.
    const late = (ok, moved) => {
      if (ok && !moved) tellServer(seen.id); // it did save, after the time limit
      if (!ok || closed || attempt !== attempts) return;
      message = moved ? ORDER_CHANGED : null;
      render();
    };
    try {
      await changeOrder(db, seen, change, late);
      tellServer(seen.id);
    } catch (err) {
      message = err.message === ORDER_CHANGED ? ORDER_CHANGED : NOT_SAVED;
    } finally {
      busy = false;
      if (!closed) render();
    }
  }

  // Tells the notification server the order changed. Not awaited and never
  // an error on screen: a missed call only means a missed notification.
  function tellServer(orderId) {
    if (!notifyServer) return;
    ctx.auth.currentUser?.getIdToken()
      .then((token) => notifyOrder(fetch, notifyServer, token, orderId))
      .catch((err) => console.warn('Could not tell the notification server', err));
  }

  async function paymentNotFound(seen) {
    const note = await askReason({ title: "Why couldn't you find the payment?" });
    if (note !== null && !closed) send(seen, rejectPaymentChange(seen, note));
  }

  async function decline(seen) {
    const reason = await askReason({ title: 'Why are you declining?', quickPicks: DECLINE_REASONS });
    if (reason !== null && !closed) send(seen, declineChange(reason));
  }

  // ---------------------------------------------------------------- drawing

  function render() {
    const o = order;
    if (!o) return;
    code.textContent = o.code;
    const ended = o.status === 'declined' || o.status === 'cancelled';
    const paid = o.payment === 'checking' || o.payment === 'received';
    const chip = storeChip(o);
    if (o.payment !== 'due') loadReceipt();

    const items = h('div', { class: 'order-items' },
      o.items.map((it) => h('div', { class: 'order-items__row' },
        h('div', {}, h('p', { class: 'order-items__name' }, itemLine(it)),
          it.note ? h('p', { class: 'order-items__note' }, it.note) : null),
        h('p', { class: 'order-items__money' }, pesos(it.lineTotal)))),
      h('div', { class: 'order-items__total' }, h('span', {}, 'Total'), h('span', {}, pesos(o.total))));

    const phone = o.customerPhone;
    top.replaceChildren(...[
      h('span', { class: `chip ${CHIP_TONE[chip] ?? ''}` }, chip),
      o.status === 'declined' && o.reason ? h('p', { class: 'order-panel__strong' }, `Reason: “${o.reason}”`) : null,
      ended && paid ? h('p', { class: 'order-panel__quiet' }, `If the payment arrived, send ${pesos(o.total)} back by GCash.`) : null,
      h('div', { class: 'order-customer' },
        h('span', { class: 'order-customer__icon' }, icon('user')),
        h('div', { class: 'order-customer__who' },
          h('p', { class: 'order-customer__name' }, o.customerName || 'Customer'),
          phone ? h('p', { class: 'order-customer__phone' }, formatPhone(phone)) : null),
        phone ? h('a', { class: 'btn btn--secondary btn--sm', href: `tel:${phone.replace(/[^0-9+]/g, '')}` },
          icon('phone'), h('span', { class: 'btn__label' }, 'Call')) : null),
    ].filter(Boolean));
    if (!chat && hasChat(o)) {
      chat = mountChat(ctx, o.id);
      chatSlot.replaceChildren(chat.el);
    }
    chat?.update(o);
    rest.replaceChildren(...[
      h('p', { class: 'order-panel__strong' }, `Pickup: ${pickupLong(o, new Date())}`),
      items,
      o.payment !== 'due' ? h('div', { class: 'pay-box' },
        h('p', { class: 'pay-box__amount' }, `Amount to check in GCash: ${pesos(o.total)}`),
        receipt(),
        h('p', { class: 'order-panel__strong' }, o.paymentRef ? `Reference: ${o.paymentRef}` : 'No reference number'),
        o.payment === 'rejected' && o.paymentNote
          ? h('p', { class: 'pay-box__note' }, `Payment not found: “${o.paymentNote}”`) : null) : null,
    ].filter(Boolean));
    // After loading or a problem, put the three parts back.
    if (top.parentNode !== body) body.replaceChildren(top, chatSlot, rest);

    const step = nextStep(o);
    const buttons = [];
    if (step.waiting) buttons.push(h('p', { class: 'order-next__waiting' }, step.waiting));
    if (step.forward) {
      const { change } = step.forward;
      buttons.push(h('button', { class: 'btn btn--primary btn--lg btn--block', type: 'button', disabled: busy, onclick: () => send(o, change) },
        h('span', { class: 'btn__label' }, step.forward.label)));
    }
    if (step.canReject) {
      buttons.push(h('button', { class: 'btn btn--secondary btn--lg btn--block', type: 'button', disabled: busy, onclick: () => paymentNotFound(o) },
        h('span', { class: 'btn__label' }, 'Payment not found')));
    }
    if (step.canDecline) {
      buttons.push(h('button', { class: 'btn order-next__decline', type: 'button', disabled: busy, onclick: () => decline(o) },
        h('span', { class: 'btn__label' }, 'Decline order')));
    }
    if (message) buttons.push(h('p', { class: 'order-next__error', role: 'alert' }, message));
    foot.replaceChildren(...(buttons.length ? [h('div', { class: 'order-next' }, buttons)] : []));
    show(foot, buttons.length > 0);
  }
}

/**
 * Asks for a reason (1–120 characters). Resolves the reason, or null when
 * the owner cancels.
 */
function askReason({ title, quickPicks = [] }) {
  return new Promise((resolve) => {
    let result = null;
    const input = h('input', { class: 'input', id: 'reason-input', maxlength: MAX_REASON, autocomplete: 'off' });
    const error = h('p', { class: 'field__error', hidden: true });
    const picks = quickPicks.map((p) => h('button', {
      class: 'reason-pick', type: 'button', 'aria-pressed': 'false',
      onclick: () => { input.value = p; mark(); input.focus(); },
    }, p));
    const mark = () => {
      for (const b of picks) b.setAttribute('aria-pressed', String(b.textContent === input.value.trim()));
      show(error, false);
      input.removeAttribute('aria-invalid');
    };
    input.addEventListener('input', mark);
    const form = h('form', { class: 'modal__form', novalidate: true },
      h('header', { class: 'modal__head' }, h('h2', { class: 'modal__title', id: 'reason-title' }, title)),
      h('div', { class: 'modal__body' },
        picks.length ? h('div', { class: 'reason-picks' }, picks) : null,
        h('div', { class: 'field' },
          h('label', { class: 'field__label', for: 'reason-input' }, 'Reason'), input, error)),
      h('footer', { class: 'modal__foot' }, h('div', { class: 'modal__actions' },
        h('button', { class: 'btn btn--secondary', type: 'button', onclick: () => dialog.close() }, h('span', { class: 'btn__label' }, 'Cancel')),
        h('button', { class: 'btn btn--primary', type: 'submit' }, h('span', { class: 'btn__label' }, 'Send')))));
    form.addEventListener('submit', (e) => {
      e.preventDefault();
      const reason = clipReason(input.value);
      if (reason === null) {
        error.textContent = REASON_ERROR;
        show(error, true);
        input.setAttribute('aria-invalid', 'true');
        input.focus();
        return;
      }
      result = reason;
      dialog.close();
    });
    const dialog = h('dialog', { class: 'modal modal--sm', id: 'reason-dialog', 'aria-labelledby': 'reason-title' }, form);
    dialog.addEventListener('close', () => { dialog.remove(); resolve(result); });
    document.body.append(dialog);
    dialog.showModal();
    input.focus();
  });
}
