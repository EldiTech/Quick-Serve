// Page-by-page lists: the store manager's stores and products, and the store
// owner's menu. One page shows at a time, with the same controls everywhere:
// "Showing 21–40 of 75 products", Previous, page numbers, Next. On a phone the
// numbers become a fixed "Page 2 of 4" picker, so nothing jumps under the thumb.

import { h, show, icon } from './dom.js';

const plural = (n, one, many = one + 's') => `${n} ${n === 1 ? one : many}`;

/** How many pages `total` items fill (at least one). */
export const pageCount = (total, size) => Math.max(1, Math.ceil(total / size));

/** `page` kept inside the pages there are, counted from 1. */
export const clampPage = (page, total, size) => Math.min(Math.max(1, page), pageCount(total, size));

/** The items on `page` (counted from 1; clamped). */
export function pageSlice(items, page, size) {
  const p = clampPage(page, items.length, size);
  return items.slice((p - 1) * size, p * size);
}

/**
 * One page of a list shown under section headings. The items are counted
 * across sections; a section that runs over a page break is on both pages,
 * each with its heading. `total` is how many the whole section has.
 * @param {{section: string, items: object[]}[]} groups
 * @returns {{section: string, items: object[], total: number}[]}
 */
export function pageOfGroups(groups, page, size) {
  const count = groups.reduce((n, g) => n + g.items.length, 0);
  const p = clampPage(page, count, size);
  const from = (p - 1) * size;
  const to = p * size;
  const out = [];
  let at = 0;
  for (const g of groups) {
    const start = Math.max(from, at);
    const end = Math.min(to, at + g.items.length);
    if (start < end) out.push({ section: g.section, items: g.items.slice(start - at, end - at), total: g.items.length });
    at += g.items.length;
  }
  return out;
}

/** The page numbers to show: first, last, and the ones around the current. */
export function pageNumbers(page, pages) {
  const wanted = new Set([1, pages, page - 1, page, page + 1]);
  const list = [...wanted].filter((n) => n >= 1 && n <= pages).sort((a, b) => a - b);
  const out = [];
  for (const n of list) {
    if (out.length && n - out[out.length - 1] > 1) out.push('…');
    out.push(n);
  }
  return out;
}

/**
 * Fills the pager under a list (and, if given, the small one above it).
 * Hidden when one page is enough. `onGo(n)` is called with the page chosen.
 */
export function renderPager(nav, top, total, page, size, noun, onGo) {
  const pages = pageCount(total, size);
  show(nav, pages > 1);
  if (top) show(top, pages > 1);
  if (pages <= 1) { nav.replaceChildren(); top?.replaceChildren(); return; }

  const first = (page - 1) * size + 1;
  const last = Math.min(total, page * size);
  const step = (dir, to) => h('button', {
    class: 'pager__step', type: 'button', disabled: dir === 'prev' ? page <= 1 : page >= pages,
    'aria-label': dir === 'prev' ? 'Previous page' : 'Next page', onclick: () => onGo(to),
  }, dir === 'prev' ? icon('chevron-left') : null, h('span', {}, dir === 'prev' ? 'Previous' : 'Next'), dir === 'next' ? icon('chevron-right') : null);

  const numbers = h('div', { class: 'pager__pages' });
  for (const n of pageNumbers(page, pages)) {
    if (n === '…') { numbers.append(h('span', { class: 'pager__gap', 'aria-hidden': 'true' }, '…')); continue; }
    numbers.append(h('button', {
      class: 'pager__num', type: 'button', 'aria-label': `Page ${n}`,
      'aria-current': n === page ? 'page' : null, onclick: () => { if (n !== page) onGo(n); },
    }, String(n)));
  }
  // On a phone: a fixed "Page 2 of 5" picker between the arrows, so nothing jumps about.
  const select = h('select', { class: 'input select', 'aria-label': 'Go to page', onchange: (e) => onGo(Number(e.target.value)) },
    Array.from({ length: pages }, (_, i) => new Option(`Page ${i + 1} of ${pages}`, String(i + 1), false, i + 1 === page)));

  nav.replaceChildren(
    h('p', { class: 'pager__summary' }, 'Showing ', h('b', {}, `${first}–${last}`), ` of ${plural(total, noun)}`),
    h('div', { class: 'pager__controls' }, step('prev', page - 1), numbers, h('label', { class: 'pager__select' }, select), step('next', page + 1)));

  top?.replaceChildren(
    h('button', { class: 'icon-btn', type: 'button', disabled: page <= 1, 'aria-label': 'Previous page', onclick: () => onGo(page - 1) }, icon('chevron-left')),
    h('span', {}, `Page ${page} of ${pages}`),
    h('button', { class: 'icon-btn', type: 'button', disabled: page >= pages, 'aria-label': 'Next page', onclick: () => onGo(page + 1) }, icon('chevron-right')));
}
