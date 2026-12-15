// The Menu tab: every item with an Available / Sold out switch, live, by
// section, 20 to a page. A port of the app's lib/store_side/menu_switches.dart.

import {
  collection, doc, onSnapshot,
} from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-firestore.js';
import { saveFields } from './save.js';
import { menuGroups } from '../lib/owner-menu.js';
import { pesos, NOT_SAVED } from '../lib/orders.js';
import { h, show, icon } from '../lib/dom.js';
import { renderPager, clampPage, pageOfGroups } from '../lib/pager.js';

/** How many items one page of the menu holds. */
export const MENU_PER_PAGE = 20;

export function mountMenu(el, ctx) {
  const { db, storeId } = ctx;
  let items = null;          // as last heard
  let error = false;
  const flipped = new Map(); // id -> the state just chosen, until the menu shows it
  const failed = new Set();  // ids whose last flip wasn't saved
  const attempts = new Map(); // id -> flips tried, so a late answer can tell it's the latest
  let sectionOrder = [];
  let page = 1;

  const searchInput = h('input', {
    class: 'input search__input', type: 'search', placeholder: 'Find an item', autocomplete: 'off', 'aria-label': 'Find an item',
  });
  const tools = h('div', { class: 'board__tools', role: 'search' },
    h('label', { class: 'search board__search' }, icon('search', 'search__icon'), searchInput));
  const body = h('div');
  const pager = h('nav', { class: 'pager', 'aria-label': 'Menu pages', hidden: true });
  el.replaceChildren(tools, body, pager);
  // A new search starts again from the first page.
  searchInput.addEventListener('input', () => { page = 1; render(); });

  function goTo(n) {
    page = n;
    render();
    // Back to the top of the list, and the keyboard with it.
    const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
    tools.scrollIntoView({ behavior: reduce ? 'auto' : 'smooth', block: 'start' });
    body.querySelector('.menu-row input')?.focus({ preventScroll: true });
  }

  let stop = null;
  function listen() {
    stop?.();
    error = false;
    stop = onSnapshot(collection(db, 'stores', storeId, 'menu'), (snap) => {
      items = snap.docs.map((d) => ({ id: d.id, ...d.data() }));
      error = false;
      // A flip the menu now shows is done.
      for (const [id, on] of flipped) {
        if (items.some((i) => i.id === id && (i.available !== false) === on)) flipped.delete(id);
      }
      render();
    }, (err) => {
      console.error('Menu failed to load', err);
      error = true;
      render();
    });
  }

  const offStore = ctx.onStore((store) => {
    sectionOrder = Array.isArray(store.menuSections) ? store.menuSections : [];
    render();
  });

  async function flip(item, on) {
    const attempt = (attempts.get(item.id) ?? 0) + 1;
    attempts.set(item.id, attempt);
    flipped.set(item.id, on);
    failed.delete(item.id);
    render();
    // A flip that lands after "Not saved" clears the message (the live menu
    // already shows it), unless the item has been flipped again since.
    const late = (ok) => {
      if (!ok || attempts.get(item.id) !== attempt) return;
      failed.delete(item.id);
      render();
    };
    try {
      await saveFields(db, doc(db, 'stores', storeId, 'menu', item.id), { available: on }, late);
    } catch {
      // Back as the menu has it, unless it was flipped again meanwhile. (The
      // local copy may already have shown the flip and cleared it from
      // flipped before the refusal came.)
      if (!flipped.has(item.id) || flipped.get(item.id) === on) {
        flipped.delete(item.id);
        failed.add(item.id);
      }
      render();
    }
  }

  function row(item) {
    const on = flipped.get(item.id) ?? item.available !== false;
    const input = h('input', { type: 'checkbox', role: 'switch', checked: on, 'aria-label': `${item.name}: available` });
    input.addEventListener('change', () => flip(item, input.checked));
    return h('li', { class: `menu-row${on ? '' : ' menu-row--off'}`, 'data-id': item.id },
      h('div', { class: 'menu-row__text' },
        h('p', { class: 'menu-row__name' }, item.name ?? ''),
        h('p', { class: 'menu-row__price' }, pesos(typeof item.price === 'number' ? item.price : 0)),
        failed.has(item.id) ? h('p', { class: 'menu-row__error', role: 'alert' }, NOT_SAVED) : null),
      h('label', { class: 'switch' }, input, h('span', { class: 'switch__text' }, on ? 'Available' : 'Sold out')));
  }

  function render() {
    const focusedId = document.activeElement?.closest?.('.menu-row')?.dataset.id;
    show(tools, !!items?.length && !error);
    show(pager, false);
    if (error) {
      body.replaceChildren(h('div', { class: 'state-card board__problem' },
        h('p', { class: 'state-card__title' }, "Couldn't load the menu. Check your connection."),
        h('div', { class: 'state-card__actions' },
          h('button', { class: 'btn btn--primary', type: 'button', onclick: listen },
            icon('refresh'), h('span', { class: 'btn__label' }, 'Try again')))));
      return;
    }
    if (!items) { body.replaceChildren(h('p', { class: 'owner-note', role: 'status' }, 'Loading the menu…')); return; }
    if (!items.length) { body.replaceChildren(h('div', { class: 'empty board__empty' }, h('p', { class: 'empty__text' }, 'No items on the menu yet.'))); return; }
    const groups = menuGroups(items, sectionOrder, searchInput.value);
    if (!groups.length) {
      body.replaceChildren(h('div', { class: 'empty board__empty' }, h('p', { class: 'empty__text' }, 'No items with that name.')));
      return;
    }
    // One page at a time; a section split across pages has its heading on
    // each, with the whole section's count.
    const count = groups.reduce((n, g) => n + g.items.length, 0);
    page = clampPage(page, count, MENU_PER_PAGE);
    body.replaceChildren(h('div', { class: 'menu-groups' }, pageOfGroups(groups, page, MENU_PER_PAGE).map((g) => h('section', { class: 'menu-group', 'aria-label': g.section },
      h('h2', { class: 'board__title' }, g.section, h('span', { class: 'board__count' }, String(g.total))),
      h('ul', { class: 'menu-list' }, g.items.map(row))))));
    renderPager(pager, null, count, page, MENU_PER_PAGE, 'item', goTo);
    if (focusedId) body.querySelector(`.menu-row[data-id="${CSS.escape(focusedId)}"] input`)?.focus();
  }

  listen();
  render();
  return { stop() { stop?.(); offStore(); } };
}
