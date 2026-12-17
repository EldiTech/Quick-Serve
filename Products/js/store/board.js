// The Orders tab: the store's orders, live, in five columns: New, To prepare,
// Preparing, Ready, Done today. Rings when an order arrives, a receipt comes
// in or a customer writes in an order's chat, while the page is open. Same queries as the app
// (lib/order/order_repository.dart watchStoreOrders).

import {
  collection, onSnapshot, query, where, Timestamp,
} from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-firestore.js';
import {
  orderOf, mergeOrders, boardSections, storeChip, pickupShort, itemCount, pesos, shouldRing,
  manilaMidnight, needsLook, receiptWaiting, CURRENT,
} from '../lib/orders.js';
import { unreadLabel } from '../lib/chat.js';
import { h, show, icon } from '../lib/dom.js';
import { ring, allowSound } from '../lib/ring.js';
import { openOrder, closeOrder } from './order-panel.js';

/** A chip's look, by its words. */
const CHIP_TONE = {
  'Check payment': 'chip--act',
  'Payment not found': 'chip--bad',
  'Waiting for payment': 'chip--plain',
  'Ready for pickup': 'chip--ok',
  'Picked up': 'chip--plain',
  Declined: 'chip--plain',
  Cancelled: 'chip--plain',
};

export function mountBoard(el, ctx) {
  const { db, storeId } = ctx;
  let current = null;   // first query's orders, null until it answers
  let recent = null;    // second query's
  let orders = null;    // merged, null until both answered
  let error = false;
  let seen = null;      // id -> {status, payment, storeUnread}, null until the first list
  let midnight = manilaMidnight(new Date());
  let stopCurrent = null;
  let stopRecent = null;

  // ---------------------------------------------------------------- layout

  const searchInput = h('input', {
    class: 'input search__input', type: 'search', placeholder: 'Find by pickup code',
    autocomplete: 'off', spellcheck: 'false', autocapitalize: 'characters', 'aria-label': 'Find by pickup code',
  });
  const clear = h('button', { class: 'icon-btn board__clear', type: 'button', 'aria-label': 'Clear search', hidden: true },
    icon('close'));
  const soundButton = h('button', { class: 'btn btn--secondary', type: 'button', hidden: true },
    icon('bell'), h('span', { class: 'btn__label' }, 'Turn on order sound'));
  const toolbar = h('div', { class: 'board__tools', role: 'search' },
    h('label', { class: 'search board__search' }, icon('search', 'search__icon'), searchInput, clear),
    soundButton);
  const body = h('div', { class: 'board__body', 'aria-live': 'off' });
  el.replaceChildren(toolbar, body);

  searchInput.addEventListener('input', () => { show(clear, searchInput.value !== ''); render(); });
  clear.addEventListener('click', () => { searchInput.value = ''; show(clear, false); render(); searchInput.focus(); });
  soundButton.addEventListener('click', async () => {
    if (await allowSound()) show(soundButton, false);
  });
  // Any click on the page also lets sound play, so the button is rarely needed.
  const unlock = () => { allowSound(); };
  document.addEventListener('pointerdown', unlock, { once: true });

  // ---------------------------------------------------------------- data

  function listen() {
    stopCurrent?.(); stopRecent?.();
    current = null; recent = null; error = false;
    stopCurrent = onSnapshot(
      query(collection(db, 'orders'), where('storeId', '==', storeId), where('status', 'in', CURRENT)),
      (snap) => { current = snap.docs.map((d) => orderOf(d.id, d.data())); heard(); },
      failed,
    );
    listenRecent();
  }

  function listenRecent() {
    stopRecent?.();
    recent = null;
    stopRecent = onSnapshot(
      query(collection(db, 'orders'), where('storeId', '==', storeId),
        where('updatedAt', '>=', Timestamp.fromDate(midnight))),
      (snap) => { recent = snap.docs.map((d) => orderOf(d.id, d.data())); heard(); },
      failed,
    );
  }

  function heard() {
    if (!current || !recent) return;
    const list = mergeOrders(current, recent);
    if (shouldRing(seen, list)) {
      ring().then((played) => { if (!played) show(soundButton, true); });
    }
    seen = new Map([...(seen ?? []),
      ...list.map((o) => [o.id, { status: o.status, payment: o.payment, storeUnread: o.storeUnread }])]);
    orders = list;
    error = false;
    render();
  }

  function failed(err) {
    console.error('Store orders failed to load', err);
    error = true;
    render();
  }

  // A new day: Done today starts again from Manila midnight. Labels such as
  // "Tomorrow" also change with the clock, so redraw every minute.
  const tick = setInterval(() => {
    const now = manilaMidnight(new Date());
    if (now.getTime() !== midnight.getTime()) {
      midnight = now;
      listenRecent();
    }
    render();
  }, 60_000);

  // ---------------------------------------------------------------- drawing

  function setTitle(list) {
    // Orders needing a look: a receipt waiting, or messages unread.
    const n = (list ?? []).filter(needsLook).length;
    document.title = n > 0 ? `(${n}) Orders · QuickServe` : 'Orders · QuickServe';
    const count = document.getElementById('tab-orders-count');
    if (count) count.textContent = n > 0 ? String(n) : '';
  }

  function note(text, ...extra) {
    return h('div', { class: 'empty board__empty' }, h('p', { class: 'empty__text' }, text), ...extra);
  }

  function card(o, now) {
    const chip = storeChip(o);
    return h('li', {},
      h('button', {
        class: `order-card${receiptWaiting(o) ? ' order-card--act' : ''}`, type: 'button', 'data-id': o.id,
        onclick: () => openOrder(o.id, ctx),
      },
      h('span', { class: 'order-card__who' }, h('strong', {}, o.code), o.customerName.trim() ? ` · ${o.customerName.trim()}` : null),
      h('span', { class: 'order-card__line' }, pickupShort(o.pickupAt, now)),
      h('span', { class: 'order-card__line' }, `${itemCount(o.itemCount)} · ${pesos(o.total)}`),
      h('span', { class: `chip ${CHIP_TONE[chip] ?? ''}` }, chip),
      o.storeUnread > 0 ? h('span', { class: 'order-card__unread' }, unreadLabel(o.storeUnread)) : null));
  }

  function render() {
    // Keep keyboard focus on the same card across redraws.
    const focusedId = document.activeElement?.closest?.('.order-card')?.dataset.id;
    setTitle(orders);
    if (error) {
      body.replaceChildren(h('div', { class: 'state-card board__problem' },
        h('p', { class: 'state-card__title' }, "Couldn't load the orders. Check your connection."),
        h('div', { class: 'state-card__actions' },
          h('button', { class: 'btn btn--primary', type: 'button', onclick: listen },
            icon('refresh'), h('span', { class: 'btn__label' }, 'Try again')))));
      return;
    }
    if (!orders) {
      body.replaceChildren(h('p', { class: 'owner-note', role: 'status' }, 'Loading orders…'));
      return;
    }
    if (orders.length === 0) {
      body.replaceChildren(note('No orders right now. New orders ring while this page is open.'));
      return;
    }
    const now = new Date();
    const sections = boardSections(orders, midnight, searchInput.value);
    const columns = h('div', { class: 'board' }, sections.map((s) => h('section', { class: 'board__col', 'aria-label': s.title },
      h('h2', { class: 'board__title' }, s.title, h('span', { class: 'board__count' }, String(s.orders.length))),
      s.orders.length
        ? h('ul', { class: 'board__list' }, s.orders.map((o) => card(o, now)))
        : h('p', { class: 'board__none' }, 'None'))));
    const nothing = sections.every((s) => s.orders.length === 0);
    body.replaceChildren(nothing ? note('No orders with that code.') : columns);
    if (focusedId) body.querySelector(`.order-card[data-id="${CSS.escape(focusedId)}"]`)?.focus();
  }

  listen();
  render();

  return {
    stop() {
      closeOrder();
      stopCurrent?.(); stopRecent?.();
      clearInterval(tick);
      document.removeEventListener('pointerdown', unlock);
      document.title = 'Orders · QuickServe';
    },
  };
}
