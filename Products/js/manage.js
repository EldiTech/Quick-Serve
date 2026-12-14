// QuickServe store manager.
// Screens: sign in -> all stores (cards) -> one store (its products and add-ons).
// Addresses: #/ for the stores, #/store/{id} for its products, #/store/{id}/addons.
//
// Data (Firestore database "default"):
//   stores/{id}                 name, category, categories, tile, order, image, pickupNote,
//                               sectionCategories, addons, address, phone, geo, createdAt
//   invites/{code}              a one-time code that links an owner's account to a store
//   stores/{id}/menu/{item}     a product
//   stores/{id}/images/{image}  a product's picture as bytes
// The app listens to the same documents, so a saved change shows there at once.

import { initializeApp } from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-app.js';
import {
  getAuth, onAuthStateChanged, signInWithEmailAndPassword, signOut,
} from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-auth.js';
import {
  getFirestore, collection, doc, getDoc, getDocs, setDoc, updateDoc, deleteDoc,
  onSnapshot, serverTimestamp, deleteField, Bytes, writeBatch,
} from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-firestore.js';
import { firebaseConfig, databaseId, localLogin, firebaseAccount } from './firebase/firebase-config.js';
import {
  TILES, numberOr, plain, badge, validImage, categoriesOf, categoryLabel, categoryKinds,
  tileColors, menuOrder,
} from './lib/stores.js';
import { classifyLogin } from './lib/owner-login.js';
import {
  MAX_GROUPS, sizeGroup, choiceGroupsOf, buildChoiceGroup, hoursRows, hoursToMap, copyGroupsToSection,
  formGroup, pricingOf,
} from './lib/choices.js';
import { accountMessage } from './lib/account-errors.js';
import { parsePin, pinText, newInviteCode, inviteDoc } from './lib/details.js';

const app = initializeApp(firebaseConfig);
const auth = getAuth(app);
const db = getFirestore(app, databaseId);

// ================================================================ constants

// Tile fills (TILES) and the other store helpers live in lib/stores.js, shared
// with the landing page, so both draw stores the way the app does.

// Addresses firestore.rules keeps for other uses; a store can't take them.
const RESERVED = new Set(['404', '_astro', 'about', 'admin', 'api', 'app', 'brand', 'credits',
  'dashboard', 'download', 'help', 'img', 'login', 'partners', 'privacy', 'quickserve',
  'robots', 's', 'signup', 'sitemap', 'store-loader', 'terms', 'www']);

const CATEGORIES = ['Food', 'Beverages', 'Food and Beverages'];
const SORTS = [
  ['order', 'Menu order'],
  ['name', 'Name A–Z'],
  ['price-asc', 'Price: low to high'],
  ['price-desc', 'Price: high to low'],
];

const STORES_PER_PAGE = 12;     // 4, 3 or 2 cards a row: always full rows
const PRODUCTS_PER_PAGE = 20;
const SLOW_MS = 10_000;         // when "taking longer than usual" appears
const MAX_SIDE = 480;           // picture size, longest side in pixels
const MAX_CHARS = 140_000;      // about 100 KB of picture

// ================================================================ small helpers

const $ = (id) => document.getElementById(id);
const show = (el, on) => { el.hidden = !on; };
const uniq = (list) => [...new Set(list.filter(Boolean))];
const peso = (n) => '₱' + Number(n).toLocaleString('en-PH');
const plural = (n, one, many = one + 's') => `${n} ${n === 1 ? one : many}`;

/** Builds an element: h('p', { class: 'x', onclick }, 'text', child). */
function h(tag, props = {}, ...children) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) {
    if (v === null || v === undefined || v === false) continue;
    if (k === 'class') el.className = v;
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
    else if (k in el && k !== 'list' && typeof v !== 'string') el[k] = v;
    else el.setAttribute(k, v === true ? '' : v);
  }
  for (const c of children.flat()) if (c !== null && c !== undefined && c !== false) el.append(c);
  return el;
}

function icon(name, cls = '') {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  svg.setAttribute('class', `icon ${cls}`.trim());
  svg.setAttribute('aria-hidden', 'true');
  const use = document.createElementNS('http://www.w3.org/2000/svg', 'use');
  use.setAttribute('href', `#i-${name}`);
  svg.append(use);
  return svg;
}

/** Every word typed must appear somewhere in [text]. */
function matchesText(text, query) {
  const words = plain(query).trim().split(/\s+/).filter(Boolean);
  if (!words.length) return true;
  const hay = plain(text);
  return words.every((w) => hay.includes(w));
}

/** Rebuilds a dropdown's choices (only when they changed) and returns the value it ends on. */
function fillSelect(select, choices, wanted) {
  const key = JSON.stringify(choices);
  if (select.dataset.choices !== key) {
    select.replaceChildren(...choices.map(([value, label]) => new Option(label, value)));
    select.dataset.choices = key;
  }
  select.value = choices.some(([v]) => v === wanted) ? wanted : choices[0][0];
  return select.value;
}

const clampPage = (page, total, size) => Math.min(Math.max(1, page), Math.max(1, Math.ceil(total / size)));

/** Rejects with code "timeout" if [promise] takes longer than [ms]. */
function withTimeout(promise, ms) {
  let timer;
  return Promise.race([
    promise,
    new Promise((_, reject) => { timer = setTimeout(() => reject(Object.assign(new Error('timeout'), { code: 'timeout' })), ms); }),
  ]).finally(() => clearTimeout(timer));
}

function friendly(err) {
  switch (err?.code) {
    case 'auth/invalid-credential':
    case 'auth/wrong-password':
    case 'auth/user-not-found':
    case 'auth/invalid-email':
      return 'The page could not sign in to Firebase. Check the account in firebase-config.js.';
    case 'auth/too-many-requests':
      return 'Too many tries. Wait a minute and try again.';
    case 'auth/network-request-failed':
    case 'unavailable':
    case 'timeout':
      return "Can't reach Firebase. Check your internet connection and try again.";
    case 'permission-denied':
      return "Firebase said no. This account isn't an admin, or the details aren't valid.";
    case 'not-found':
      return 'That was deleted meanwhile.';
    default:
      return 'Something went wrong. Try again.';
  }
}

// ================================================================ store helpers

/** The store's document id: a lowercase address made from its name. */
function slugify(name) {
  let slug = name.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
    .replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 40).replace(/-+$/, '');
  if (!slug) slug = 'store';
  if (RESERVED.has(slug)) slug += '-store';
  return slug;
}

/** The icon(s) for a category line: fork for food, cup for drinks. */
const categoryIcons = (label) => categoryKinds(label).map((kind) => icon(kind));

function categoryLine(label) {
  const icons = categoryIcons(label);
  return h('span', { class: 'cat' },
    icons.length ? h('span', { class: 'cat__icons' }, icons) : null,
    h('span', { class: 'cat__text' }, label || 'No category'));
}

/** Paints [el] as the app's store tile: the logo on white, or the colour with its badge. */
function paintTile(el, tileKey, name, image) {
  const [from, to] = tileColors(tileKey);
  el.style.setProperty('--tile-from', from);
  el.style.setProperty('--tile-to', to);
  if (validImage(image)) {
    el.classList.add('tile--logo');
    el.replaceChildren(h('img', { src: image, alt: '', decoding: 'async' }));
  } else {
    el.classList.remove('tile--logo');
    el.replaceChildren(h('span', { class: 'tile__badge' }, badge(name)));
  }
}

const addonsOf = (store) => (Array.isArray(store?.addons) ? store.addons : []);

const sizeOptions = (item) => {
  const group = Array.isArray(item.optionGroups) ? item.optionGroups.find((g) => g?.name === 'Size') : null;
  return Array.isArray(group?.options) && group.options.length ? group.options : null;
};

// ================================================================ state

const state = {
  admin: false,
  route: { name: 'stores' },
  stores: [],
  storesReady: false,
  storesError: null,
  storesSlow: false,
  unsubStores: null,
  storesTimer: 0,
  menu: emptyMenu(),
  storeFilter: { q: '', cat: '' },
  productFilter: { q: '', section: '', stock: '', sort: 'order' },
  addonFilter: { q: '', group: '' },
  storePage: 1,
  productPage: 1,
};

function emptyMenu() {
  return { storeId: null, items: [], ready: false, error: null, slow: false, unsub: null, timer: 0 };
}

const currentStore = () => (state.route.name === 'store' ? state.stores.find((s) => s.id === state.route.id) ?? null : null);

// ================================================================ toasts, busy buttons, offline

function toast(message, tone = 'success') {
  const box = $('toasts');
  const el = h('div', { class: `toast toast--${tone}`, role: tone === 'error' ? 'alert' : null },
    icon(tone === 'error' ? 'alert' : 'check'), h('span', {}, message));
  box.append(el);
  while (box.children.length > 3) box.firstElementChild.remove();
  setTimeout(() => {
    el.classList.add('is-leaving');
    setTimeout(() => el.remove(), 200);
  }, tone === 'error' ? 6000 : 3500);
}

/** Shows a button at work (spinner, new label, can't be pressed again), or restores it. */
function setBusy(btn, busy, label) {
  const text = btn.querySelector('.btn__label') ?? btn;
  if (busy) {
    if (btn.dataset.idle === undefined) btn.dataset.idle = text.innerHTML;
    if (label) text.textContent = label;
    btn.classList.add('is-busy');
    btn.disabled = true;
    btn.setAttribute('aria-busy', 'true');
  } else {
    if (btn.dataset.idle !== undefined) text.innerHTML = btn.dataset.idle;
    delete btn.dataset.idle;
    btn.classList.remove('is-busy');
    btn.disabled = false;
    btn.removeAttribute('aria-busy');
  }
}

/** Sets a button's label (keeping its icon); safe while it is busy. */
function setLabel(btn, text) {
  if (btn.dataset.idle !== undefined) btn.dataset.idle = text;
  else (btn.querySelector('.btn__label') ?? btn).textContent = text;
}

function updateOffline() {
  show($('offline'), !navigator.onLine);
}
addEventListener('online', updateOffline);
addEventListener('offline', updateOffline);
updateOffline();

/** Runs a save; if it hangs (a bad connection), says so instead of spinning silently. */
async function saving(statusEl, work) {
  const slow = setTimeout(() => {
    statusEl.textContent = 'Still saving… This is taking longer than usual. Check your connection.';
    statusEl.classList.add('is-info');
    show(statusEl, true);
  }, 8000);
  try {
    return await work();
  } finally {
    clearTimeout(slow);
    if (statusEl.classList.contains('is-info')) {
      statusEl.classList.remove('is-info');
      show(statusEl, false);
    }
  }
}

// ================================================================ field errors

/** Marks a field as wrong, shows why under it, and puts the cursor there. */
function fieldError(target, message) {
  const el = typeof target === 'string' ? $(target) : target;
  const field = el.closest('.field');
  const msg = field?.querySelector(':scope > .field__error');
  el.setAttribute('aria-invalid', 'true');
  if (msg) {
    if (!msg.id) msg.id = `${el.id || field.id}-error`;
    msg.textContent = message;
    show(msg, true);
    const described = new Set((el.getAttribute('aria-describedby') ?? '').split(/\s+/).filter(Boolean));
    described.add(msg.id);
    el.setAttribute('aria-describedby', [...described].join(' '));
  }
  const focusable = el.matches('input, select, textarea, button') ? el : el.querySelector('input');
  focusable?.focus();
  return false;
}

function clearErrors(form) {
  for (const el of form.querySelectorAll('[aria-invalid]')) el.removeAttribute('aria-invalid');
  for (const msg of form.querySelectorAll('.field__error')) show(msg, false);
}

/** Typing in a field clears its own message. */
function clearOnInput(form) {
  form.addEventListener('input', (e) => {
    const field = e.target.closest('.field');
    if (!field) return;
    for (const el of field.querySelectorAll('[aria-invalid]')) el.removeAttribute('aria-invalid');
    if (field.getAttribute('aria-invalid')) field.removeAttribute('aria-invalid');
    const msg = field.querySelector(':scope > .field__error');
    if (msg) show(msg, false);
  });
}

// ================================================================ dialogs

/** What a form holds right now, to tell whether it was changed. */
function snapshot(form, extra = '') {
  const values = [...form.elements].map((e) => (e.type === 'checkbox' || e.type === 'radio' ? e.checked : e.type === 'file' ? '' : e.value));
  return JSON.stringify(values) + extra;
}

const modals = new Map();   // dialog -> { dirty(): bool }

function setupModal(dialog, { dirty = () => false } = {}) {
  modals.set(dialog, { dirty });
  const tryClose = async () => {
    if (dirty() && !(await confirmBox({
      title: 'Discard your changes?', text: "What you typed here hasn't been saved.",
      ok: 'Discard', icon: 'alert',
    }))) return;
    dialog.close();
  };
  for (const b of dialog.querySelectorAll('[data-close]')) b.addEventListener('click', tryClose);
  dialog.addEventListener('cancel', (e) => { e.preventDefault(); tryClose(); });
  // A click on the dark backdrop closes it, unless the click started inside.
  let downOnBackdrop = false;
  dialog.addEventListener('pointerdown', (e) => { downOnBackdrop = e.target === dialog; });
  dialog.addEventListener('click', (e) => { if (e.target === dialog && downOnBackdrop) tryClose(); });
  dialog.addEventListener('close', () => restoreFocus(dialog));
}

function openModal(dialog, focusEl) {
  dialog.opener = document.activeElement;
  dialog.openerKey = document.activeElement?.dataset?.focusKey ?? null;
  dialog.showModal();
  dialog.querySelector('.modal__body')?.scrollTo(0, 0);
  (focusEl ?? dialog.querySelector('input, select, textarea, button'))?.focus();
}

function restoreFocus(dialog) {
  if (document.querySelector('dialog[open]')) return;
  let target = dialog.opener?.isConnected ? dialog.opener : null;
  if (!target && dialog.openerKey) target = document.querySelector(`[data-focus-key="${CSS.escape(dialog.openerKey)}"]`);
  target?.focus({ preventScroll: true });
}

function closeAllDialogs() {
  for (const d of document.querySelectorAll('dialog[open]')) d.close();
}

/** "Are you sure?" Resolves true when the red button is pressed. */
function confirmBox({ title, text, ok = 'Delete', icon: iconName = 'trash' }) {
  const dialog = $('confirm-dialog');
  $('confirm-title').textContent = title;
  $('confirm-text').textContent = text;
  setLabel($('confirm-ok'), ok);
  $('confirm-icon').replaceChildren(icon(iconName));
  dialog.returnValue = '';
  const opener = document.activeElement;
  dialog.showModal();
  $('confirm-cancel').focus();
  return new Promise((resolve) => {
    dialog.addEventListener('close', () => {
      if (opener?.isConnected) opener.focus({ preventScroll: true });
      resolve(dialog.returnValue === 'ok');
    }, { once: true });
  });
}

// ================================================================ views and routing

const VIEWS = ['boot', 'login', 'problem', 'stores', 'store'];
function showView(name) {
  for (const v of VIEWS) show($(`view-${v}`), v === name);
  document.body.dataset.view = name;
}

function parseHash() {
  const parts = location.hash.replace(/^#\/?/, '').split('/').filter(Boolean).map((p) => {
    try { return decodeURIComponent(p); } catch { return p; }
  });
  if (parts[0] === 'store' && parts[1]) return { name: 'store', id: parts[1], tab: parts[2] === 'addons' ? 'addons' : 'products' };
  return { name: 'stores' };
}

const hrefFor = (r) => (r.name === 'store'
  ? `#/store/${encodeURIComponent(r.id)}${r.tab === 'addons' ? '/addons' : ''}`
  : '#/');

function go(route) {
  const href = hrefFor(route);
  if (location.hash === href) onRoute();
  else location.hash = href;
}

addEventListener('hashchange', onRoute);

function onRoute() {
  if (!state.admin) return;
  const prev = state.route;
  const next = parseHash();
  state.route = next;
  closeAllDialogs();

  if (next.name === 'stores') {
    stopMenu();
    showView('stores');
    renderStores();
    if (prev.name === 'store') {
      // Back on the list: return to the card you came from.
      const card = document.querySelector(`[data-focus-key="store:${CSS.escape(prev.id)}"]`);
      if (card) { card.focus({ preventScroll: true }); card.scrollIntoView({ block: 'center' }); }
      else $('stores-title').focus({ preventScroll: true });
    }
    return;
  }

  const newStore = prev.name !== 'store' || prev.id !== next.id;
  if (newStore) {
    Object.assign(state.productFilter, { q: '', section: '', stock: '', sort: 'order' });
    Object.assign(state.addonFilter, { q: '', group: '' });
    $('pf-q').value = '';
    $('af-q').value = '';
    state.productPage = 1;
    startMenu(next.id);
  }
  showView('store');
  renderStore();
  if (newStore) {
    scrollTo({ top: 0 });
    $('store-name').focus({ preventScroll: true });
  }
}

// ================================================================ signing in

let authKnown = false;
onAuthStateChanged(auth, (user) => {
  if (!authKnown) {
    authKnown = true;
    clearTimeout(window.__boot?.timer);
  }
  handleUser(user);
});

function resetSession() {
  closeAllDialogs();
  state.admin = false;
  stopStores();
  stopMenu();
  clearPictures();
}

// Set when a signed-in account turned out not to be an owner: it is signed
// out, and the sign-in card says why.
let refused = null;

function loginError(text) {
  $('login-error').textContent = text;
  show($('login-error'), true);
  $('login-password').select();
}

async function handleUser(user) {
  resetSession();
  if (!user) {
    show($('account'), false);
    setBusy($('login-submit'), false);
    $('login-password').value = '';
    showView('login');
    if (refused !== null) {
      if (!$('login-username').value.trim()) $('login-username').value = refused.email;
      loginError(`${refused.email || 'This account'} isn't a store owner account, so it can't open the store manager. `
        + 'Only store owners can sign in here.');
      refused = null;
    }
    return;
  }
  $('account-email').textContent = user.email ?? '';
  $('account-email').parentElement.title = user.email ?? '';
  show($('account'), true);
  await checkAdmin(user);
}

async function checkAdmin(user) {
  // Signing in keeps its own spinner on the button; a returning visit shows the start-up one.
  if ($('view-login').hidden) showView('boot');
  try {
    const snap = await withTimeout(getDoc(doc(db, 'admins', user.uid)), 15_000);
    if (auth.currentUser?.uid !== user.uid) return;
    if (snap.exists()) {
      state.admin = true;
      startStores();
      onRoute();
    } else {
      // Not an owner (a customer account, say): never let it in. Owners are
      // made by hand in the admins collection; no page can add one.
      refused = { email: user.email ?? '' };
      await signOut(auth);
      return;
    }
  } catch (err) {
    if (auth.currentUser?.uid !== user.uid) return;
    $('problem-text').textContent = friendly(err);
    showView('problem');
  } finally {
    setBusy($('login-submit'), false);
    setBusy($('problem-retry'), false);
  }
}

clearOnInput($('login-form'));
$('login-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const form = e.currentTarget;
  clearErrors(form);
  show($('login-error'), false);
  const identifier = $('login-username').value.trim();
  const password = $('login-password').value;
  if (!identifier) return fieldError('login-username', 'Enter your email or username.');
  if (!password) return fieldError('login-password', 'Enter your password.');
  const kind = classifyLogin(identifier, password, localLogin);
  if (kind === 'gate-wrong' || kind === 'unknown') {
    return loginError(kind === 'unknown' && identifier.includes('@')
      ? "That email address doesn't look right."
      : 'That username or password is not right.');
  }
  setBusy($('login-submit'), true, 'Signing in…');
  try {
    if (kind === 'gate') {
      // The owner username: sign in to Firebase as the admin account behind it.
      await signInWithEmailAndPassword(auth, firebaseAccount.email, firebaseAccount.password);
    } else {
      // An email: Firebase checks the password, then checkAdmin() checks it's an owner.
      await signInWithEmailAndPassword(auth, identifier, password);
    }
  } catch (err) {
    setBusy($('login-submit'), false);
    loginError(kind === 'gate' ? friendly(err) : accountMessage(err?.code, 'logIn').message);
  }
});

$('sign-out').addEventListener('click', () => signOut(auth));

$('problem-retry').addEventListener('click', () => {
  if (!auth.currentUser) return;
  setBusy($('problem-retry'), true, 'Trying…');
  checkAdmin(auth.currentUser);
});

// ================================================================ the stores, live

function startStores() {
  stopStores();
  state.storesReady = false;
  state.storesError = null;
  state.storesSlow = false;
  state.storesTimer = setTimeout(() => {
    if (state.storesReady) return;
    state.storesSlow = true;
    onStoresChanged();
  }, SLOW_MS);
  state.unsubStores = onSnapshot(collection(db, 'stores'), (snap) => {
    clearTimeout(state.storesTimer);
    // Same order the app uses: `order` first, then name.
    state.stores = snap.docs.map((d) => ({ id: d.id, ...d.data() })).sort(menuOrder);
    state.storesReady = true;
    state.storesError = null;
    state.storesSlow = false;
    onStoresChanged();
  }, (err) => {
    clearTimeout(state.storesTimer);
    state.storesError = friendly(err);
    state.storesSlow = false;
    onStoresChanged();
  });
  onStoresChanged();
}

function stopStores() {
  state.unsubStores?.();
  state.unsubStores = null;
  clearTimeout(state.storesTimer);
  state.stores = [];
  state.storesReady = false;
}

function onStoresChanged() {
  if (!state.admin) return;
  if (state.route.name === 'stores') renderStores();
  else renderStore();
}

for (const id of ['stores-retry', 'stores-slow-retry']) $(id).addEventListener('click', startStores);

// ================================================================ all stores

$('stores-q').addEventListener('input', (e) => { state.storeFilter.q = e.target.value; state.storePage = 1; renderStores(); });
$('stores-cat').addEventListener('change', (e) => { state.storeFilter.cat = e.target.value; state.storePage = 1; renderStores(); });
for (const id of ['stores-clear', 'stores-nomatch-clear']) {
  $(id).addEventListener('click', () => {
    Object.assign(state.storeFilter, { q: '', cat: '' });
    $('stores-q').value = '';
    state.storePage = 1;
    renderStores();
    $('stores-q').focus();
  });
}
for (const id of ['add-store', 'stores-empty-add']) $(id).addEventListener('click', () => openStoreForm(null));

function renderStores() {
  const grid = $('store-grid');
  const { stores, storesReady: ready, storesError: error } = state;
  const loading = !ready && !error;

  show($('stores-error'), !!error);
  $('stores-error-text').textContent = error ?? '';
  show($('stores-slow'), loading && state.storesSlow);
  grid.setAttribute('aria-busy', String(loading));

  if (!ready) {
    for (const id of ['stores-toolbar', 'stores-results', 'stores-empty', 'stores-nomatch', 'stores-pager']) show($(id), false);
    delete grid.dataset.painted;
    grid.replaceChildren(...(loading ? storeSkeletons(8) : []));
    grid.classList.toggle('skeleton', loading);
    return;
  }
  grid.classList.remove('skeleton');

  const f = state.storeFilter;
  const categories = uniq([...CATEGORIES, ...stores.map((x) => x.category)]);
  f.cat = fillSelect($('stores-cat'), [['', 'All categories'], ...categories.map((c) => [c, c])], f.cat);
  const narrowed = !!(f.q.trim() || f.cat);
  const shown = stores.filter((x) => (!f.cat || x.category === f.cat)
    && matchesText(`${x.name} ${x.category}`, f.q));

  show($('stores-toolbar'), stores.length > 0);
  show($('stores-results'), stores.length > 0);
  show($('stores-empty'), stores.length === 0);
  show($('stores-nomatch'), stores.length > 0 && shown.length === 0);
  show($('stores-clear'), narrowed);
  $('stores-count').replaceChildren(...(narrowed
    ? [h('b', {}, String(shown.length)), ` of ${plural(stores.length, 'store')} match`]
    : [h('b', {}, String(stores.length)), stores.length === 1 ? ' store' : ' stores']));

  state.storePage = clampPage(state.storePage, shown.length, STORES_PER_PAGE);
  const goTo = (n) => {
    state.storePage = n;
    renderStores();
    $('stores-title').scrollIntoView({ behavior: 'smooth', block: 'start' });
  };
  renderPager($('stores-pager'), $('stores-pager-top'), shown.length, state.storePage, STORES_PER_PAGE, 'store', goTo);

  const onPage = shown.slice((state.storePage - 1) * STORES_PER_PAGE, state.storePage * STORES_PER_PAGE);
  const paintKey = String(state.storePage);
  const entering = grid.dataset.painted !== paintKey;
  grid.dataset.painted = paintKey;
  keepFocus(() => grid.replaceChildren(...onPage.map((s) => h('li', {}, storeCard(s)))));
  if (entering) playEnter(grid, '.store-card');
}

function storeCard(s) {
  const tile = h('div', { class: 'tile', 'aria-hidden': 'true' });
  paintTile(tile, s.tile, String(s.name ?? ''), s.image);
  const label = categoryLabel(s);
  return h('a', {
    class: 'store-card', href: hrefFor({ name: 'store', id: s.id }), 'data-focus-key': `store:${s.id}`,
    'aria-label': `${s.name || 'Unnamed store'}, ${label || 'no category'}, position ${numberOr(s.order)}`,
  },
  tile,
  h('div', { class: 'store-card__body' },
    h('p', { class: 'store-card__name' }, s.name || 'Unnamed store'),
    h('p', { class: 'store-card__meta' },
      categoryLine(label),
      h('span', { class: 'store-card__order', title: 'Position in the app' }, `#${numberOr(s.order)}`))));
}

function storeSkeletons(n) {
  return Array.from({ length: n }, () => h('li', { 'aria-hidden': 'true' },
    h('div', { class: 'store-card store-card--skeleton' },
      h('span', { class: 'bone bone--tile' }),
      h('div', { class: 'store-card__body' },
        h('span', { class: 'bone', style: 'height:18px;width:70%' }),
        h('span', { class: 'bone', style: 'height:14px;width:45%;margin-top:10px' })))));
}

/** Re-renders without losing the keyboard's place: focus goes back to the same control. */
function keepFocus(render) {
  const key = document.activeElement?.dataset?.focusKey;
  render();
  if (key && !document.activeElement?.isConnected) {
    document.querySelector(`[data-focus-key="${CSS.escape(key)}"]`)?.focus({ preventScroll: true });
  }
}

// ================================================================ pagination

/** Fills the pager under a list (and the small one above it). Hidden when one page is enough. */
function renderPager(nav, top, total, page, size, noun, onGo) {
  const pages = Math.max(1, Math.ceil(total / size));
  show(nav, pages > 1);
  show(top, pages > 1);
  if (pages <= 1) { nav.replaceChildren(); top.replaceChildren(); return; }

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

  top.replaceChildren(
    h('button', { class: 'icon-btn', type: 'button', disabled: page <= 1, 'aria-label': 'Previous page', onclick: () => onGo(page - 1) }, icon('chevron-left')),
    h('span', {}, `Page ${page} of ${pages}`),
    h('button', { class: 'icon-btn', type: 'button', disabled: page >= pages, 'aria-label': 'Next page', onclick: () => onGo(page + 1) }, icon('chevron-right')));
}

/** The page numbers to show: first, last, and the ones around the current. */
function pageNumbers(page, pages) {
  const wanted = new Set([1, pages, page - 1, page, page + 1]);
  const list = [...wanted].filter((n) => n >= 1 && n <= pages).sort((a, b) => a - b);
  const out = [];
  for (const n of list) {
    if (out.length && n - out[out.length - 1] > 1) out.push('…');
    out.push(n);
  }
  return out;
}

// ================================================================ one store

function renderStore() {
  if (state.route.name !== 'store') return;
  const store = currentStore();
  const missing = state.storesReady && !store;
  show($('store-layout'), !missing);
  show($('store-missing'), missing);
  if (missing) return;

  const tab = state.route.tab;
  $('tab-products').href = hrefFor({ name: 'store', id: state.route.id, tab: 'products' });
  $('tab-addons').href = hrefFor({ name: 'store', id: state.route.id, tab: 'addons' });
  for (const [id, on] of [['tab-products', tab === 'products'], ['tab-addons', tab === 'addons']]) {
    if (on) $(id).setAttribute('aria-current', 'page'); else $(id).removeAttribute('aria-current');
  }
  show($('panel-products'), tab === 'products');
  show($('panel-addons'), tab === 'addons');
  show($('add-product'), tab === 'products');
  show($('add-addon'), tab === 'addons');

  renderSummary(store);
  renderProducts(store);
  renderAddons(store);
}

function renderSummary(store) {
  const summary = $('store-summary');
  summary.classList.toggle('skeleton', !store);
  $('edit-store').disabled = !store;
  $('store-invite').disabled = !store;
  $('add-product').disabled = !store;
  $('add-addon').disabled = !store;
  if (!store) {
    $('store-tile').replaceChildren();
    $('store-tile').classList.remove('tile--logo');
    $('store-tile').style.setProperty('--tile-from', 'var(--paper-deep)');
    $('store-tile').style.setProperty('--tile-to', 'var(--paper-deep)');
    $('store-name').replaceChildren(h('span', { class: 'bone', style: 'height:24px;width:70%' }));
    $('store-cats').replaceChildren();
    for (const id of ['store-order', 'store-products-count', 'store-addons-count']) $(id).textContent = '…';
    show($('store-note-box'), false);
    $('tab-products-count').textContent = '';
    $('tab-addons-count').textContent = '';
    document.title = 'QuickServe · Store manager';
    return;
  }
  const name = store.name || 'Unnamed store';
  document.title = `${name} · QuickServe store manager`;
  paintTile($('store-tile'), store.tile, name, store.image);
  $('store-name').textContent = name;
  const cats = categoriesOf(store);
  $('store-cats').replaceChildren(...(cats.length
    ? cats.map((c) => h('span', { class: 'chip' }, icon(c === 'Food' ? 'food' : 'cup'), c))
    : [h('span', { class: 'chip chip--plain' }, store.category || 'No category')]));
  $('store-order').textContent = String(numberOr(store.order));
  const m = state.menu;
  const products = m.storeId === store.id && m.ready ? m.items.length : null;
  $('store-products-count').textContent = products === null ? '…' : String(products);
  $('store-addons-count').textContent = String(addonsOf(store).length);
  $('tab-products-count').textContent = products === null ? '' : String(products);
  $('tab-addons-count').textContent = String(addonsOf(store).length);
  const note = typeof store.pickupNote === 'string' ? store.pickupNote.trim() : '';
  $('store-note').textContent = note;
  show($('store-note-box'), !!note);
}

$('edit-store').addEventListener('click', () => { const s = currentStore(); if (s) openStoreForm(s); });

// ---------------------------------------------------------------- owner invites

// A code the store's owner types in the app (Profile, I run a store) to manage
// the store's orders. It works once and lasts 7 days.
$('store-invite').addEventListener('click', async () => {
  const store = currentStore();
  const uid = auth.currentUser?.uid;
  if (!store || !uid) return;
  const btn = $('store-invite');
  setBusy(btn, true, 'Creating…');
  try {
    const code = newInviteCode();
    const invite = inviteDoc(store.id, uid, new Date());
    await withTimeout(setDoc(doc(db, 'invites', code), { ...invite, createdAt: serverTimestamp() }), 15_000);
    showInvite(store, code, invite.expiresAt);
  } catch (err) {
    toast(friendly(err), 'error');
  } finally {
    setBusy(btn, false);
  }
});

function showInvite(store, code, expiresAt) {
  const dialog = $('invite-dialog');
  $('invite-title').textContent = `Invite code for ${store.name || 'this store'}`;
  $('invite-code').textContent = code;
  const until = expiresAt.toLocaleDateString('en-PH',
    { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Asia/Manila' });
  $('invite-until').textContent = `Valid until ${until}`;
  setLabel($('invite-copy'), 'Copy');
  dialog.returnValue = '';
  dialog.showModal();
  $('invite-copy').focus();
  dialog.addEventListener('close', () => {
    const opener = $('store-invite');
    if (opener.isConnected && !opener.disabled) opener.focus({ preventScroll: true });
  }, { once: true });
}

$('invite-copy').addEventListener('click', async () => {
  const code = $('invite-code').textContent;
  try {
    await navigator.clipboard.writeText(code);
    setLabel($('invite-copy'), 'Copied');
  } catch {
    // No clipboard (an old browser, or not allowed): select the code instead.
    getSelection().selectAllChildren($('invite-code'));
    setLabel($('invite-copy'), 'Press Ctrl+C');
  }
});
for (const id of ['add-product', 'products-empty-add']) $(id).addEventListener('click', () => openProductForm(null));
for (const id of ['add-addon', 'addons-empty-add']) $(id).addEventListener('click', () => openAddonForm(null));

// ---------------------------------------------------------------- the menu, live

function startMenu(storeId) {
  stopMenu();
  const m = emptyMenu();
  m.storeId = storeId;
  state.menu = m;
  m.timer = setTimeout(() => {
    if (state.menu !== m || m.ready) return;
    m.slow = true;
    renderStore();
  }, SLOW_MS);
  m.unsub = onSnapshot(collection(db, 'stores', storeId, 'menu'), (snap) => {
    if (state.menu !== m) return;
    clearTimeout(m.timer);
    m.items = snap.docs.map((d) => ({ id: d.id, ...d.data() }));
    m.ready = true;
    m.error = null;
    m.slow = false;
    renderStore();
  }, (err) => {
    if (state.menu !== m) return;
    clearTimeout(m.timer);
    m.error = friendly(err);
    m.slow = false;
    renderStore();
  });
}

function stopMenu() {
  state.menu.unsub?.();
  clearTimeout(state.menu.timer);
  state.menu = emptyMenu();
}

for (const id of ['products-retry', 'products-slow-retry']) {
  $(id).addEventListener('click', () => { if (state.route.name === 'store') { startMenu(state.route.id); renderStore(); } });
}

// ---------------------------------------------------------------- product pictures
// A picture is fetched only when its product is on screen, a few at a time,
// and kept for the rest of the visit: pictures never change (a new one gets a
// new id), so nothing is downloaded twice.

const pictures = new Map();     // "storeId/imageId" -> { url, promise, failed }
const pictureQueue = [];
let picturesActive = 0;
const MAX_PICTURES = 400;

function picture(storeId, imageId) {
  const key = `${storeId}/${imageId}`;
  let entry = pictures.get(key);
  if (entry) return entry;
  entry = { url: null, failed: false };
  entry.promise = new Promise((resolve) => { pictureQueue.push({ storeId, imageId, entry, resolve }); });
  pictures.set(key, entry);
  if (pictures.size > MAX_PICTURES) {
    const [oldKey, old] = pictures.entries().next().value;
    if (old.url) URL.revokeObjectURL(old.url);
    pictures.delete(oldKey);
  }
  pumpPictures();
  return entry;
}

function pumpPictures() {
  while (picturesActive < 6 && pictureQueue.length) {
    const job = pictureQueue.shift();
    picturesActive++;
    getDoc(doc(db, 'stores', job.storeId, 'images', job.imageId))
      .then((snap) => {
        if (!snap.exists()) throw new Error('missing');
        const { data, type } = snap.data();
        job.entry.url = URL.createObjectURL(new Blob([data.toUint8Array()], { type }));
      })
      .catch(() => { job.entry.failed = true; pictures.delete(`${job.storeId}/${job.imageId}`); })
      .finally(() => { picturesActive--; job.resolve(job.entry); pumpPictures(); });
  }
}

function rememberPicture(storeId, imageId, url) {
  pictures.set(`${storeId}/${imageId}`, { url, failed: false, promise: Promise.resolve() });
}

function clearPictures() {
  for (const e of pictures.values()) if (e.url) URL.revokeObjectURL(e.url);
  pictures.clear();
  pictureQueue.length = 0;
}

/** The product's picture as the app draws it: the photo, or the store's colour with the initial. */
function productThumb(item, store, { url: forcedUrl, cleared = false } = {}) {
  const el = h('div', { class: 'thumb' });
  const [from, to] = tileColors(store?.tile);
  el.style.setProperty('--tile-from', from);
  el.style.setProperty('--tile-to', to);
  const fallback = () => {
    el.classList.remove('is-loading');
    el.classList.add('thumb--fallback');
    el.replaceChildren(h('span', { 'aria-hidden': 'true' }, badge(String(item.name ?? '').replace(/\s*\d+$/, '') || '?')));
  };
  const put = (url) => {
    const img = h('img', { alt: '', decoding: 'async' });
    img.addEventListener('load', () => { img.classList.add('is-loaded'); el.classList.remove('is-loading'); });
    img.addEventListener('error', fallback);
    img.src = url;
    if (img.complete && img.naturalWidth) img.classList.add('is-loaded');
    el.replaceChildren(img);
  };
  const imageId = item.image?.id;
  if (forcedUrl) put(forcedUrl);
  else if (!imageId || cleared || !store) fallback();
  else {
    const entry = picture(store.id, imageId);
    if (entry.url) put(entry.url);
    else {
      el.classList.add('is-loading');
      entry.promise.then((e) => { if (!el.isConnected && !el.dataset.preview) return; if (e.url) put(e.url); else fallback(); });
    }
  }
  return el;
}

// ---------------------------------------------------------------- products

$('pf-q').addEventListener('input', (e) => { state.productFilter.q = e.target.value; state.productPage = 1; renderProducts(currentStore()); });
for (const [id, key] of [['pf-section', 'section'], ['pf-stock', 'stock'], ['pf-sort', 'sort']]) {
  $(id).addEventListener('change', (e) => { state.productFilter[key] = e.target.value; state.productPage = 1; renderProducts(currentStore()); });
}
for (const id of ['products-clear', 'products-nomatch-clear']) {
  $(id).addEventListener('click', () => {
    Object.assign(state.productFilter, { q: '', section: '', stock: '', sort: 'order' });
    $('pf-q').value = '';
    state.productPage = 1;
    renderProducts(currentStore());
    $('pf-q').focus();
  });
}

function renderProducts(store) {
  const m = state.menu;
  const list = $('product-list');
  const loading = !store || (!m.ready && !m.error);

  show($('products-error'), !!m.error);
  $('products-error-text').textContent = m.error ?? '';
  show($('products-slow'), loading && m.slow);
  list.setAttribute('aria-busy', String(loading));

  if (!m.ready || !store) {
    for (const id of ['products-toolbar', 'products-jump', 'products-results', 'products-empty', 'products-nomatch', 'products-pager']) show($(id), false);
    list.classList.toggle('skeleton', loading);
    delete list.dataset.painted; // the next real paint is a first load, so it gets the entrance
    list.replaceChildren(...(loading ? [itemSkeletons(8, true)] : []));
    return;
  }
  list.classList.remove('skeleton');

  const f = state.productFilter;
  const all = [...m.items].sort(menuOrder);
  f.section = fillSelect($('pf-section'), [['', 'All sections'], ...uniq(all.map((p) => p.section)).map((x) => [x, x])], f.section);
  f.stock = fillSelect($('pf-stock'), [['', 'All items'], ['available', 'In stock'], ['soldout', 'Sold out']], f.stock);
  f.sort = fillSelect($('pf-sort'), SORTS, f.sort);

  const narrowed = !!(f.q.trim() || f.section || f.stock);
  const items = all.filter((p) => (!f.section || p.section === f.section)
    && (!f.stock || (f.stock === 'soldout') === (p.available === false))
    && matchesText(`${p.name} ${p.section} ${(p.tags ?? []).join(' ')} ${p.description ?? ''}`, f.q));
  const byName = (a, b) => String(a.name).localeCompare(String(b.name));
  if (f.sort === 'name') items.sort(byName);
  if (f.sort === 'price-asc') items.sort((a, b) => numberOr(a.price) - numberOr(b.price) || byName(a, b));
  if (f.sort === 'price-desc') items.sort((a, b) => numberOr(b.price) - numberOr(a.price) || byName(a, b));

  show($('products-toolbar'), all.length > 0);
  show($('products-results'), all.length > 0);
  show($('products-empty'), all.length === 0);
  $('products-empty-text').textContent = `Add the first product to ${store.name || 'this store'}'s menu. It shows in the app as soon as you save it.`;
  show($('products-nomatch'), all.length > 0 && items.length === 0);
  show($('products-clear'), narrowed || f.sort !== 'order');
  const soldOut = all.filter((p) => p.available === false).length;
  $('products-count').replaceChildren(...(narrowed
    ? [h('b', {}, String(items.length)), ` of ${plural(all.length, 'product')} match`]
    : [h('b', {}, String(all.length)), all.length === 1 ? ' product' : ' products',
      soldOut ? ` · ${soldOut} sold out` : '']));

  renderJump(items, f.sort === 'order');

  state.productPage = clampPage(state.productPage, items.length, PRODUCTS_PER_PAGE);
  renderPager($('products-pager'), $('products-pager-top'), items.length, state.productPage, PRODUCTS_PER_PAGE, 'product', (n) => {
    state.productPage = n;
    renderProducts(currentStore());
    $('panel-products').scrollIntoView({ behavior: 'smooth', block: 'start' });
  });

  const onPage = items.slice((state.productPage - 1) * PRODUCTS_PER_PAGE, state.productPage * PRODUCTS_PER_PAGE);
  const blocks = [];
  if (f.sort !== 'order') {
    // A sorted list stays one list; each row says which section it is in.
    blocks.push(h('ul', { class: 'items' }, onPage.map((item) => productRow(item, store, true))));
  } else {
    // In menu order: grouped by section, in the order each first appears.
    const sections = new Map();
    for (const item of onPage) {
      const key = item.section || 'Other';
      if (!sections.has(key)) sections.set(key, []);
      sections.get(key).push(item);
    }
    for (const [name, group] of sections) {
      const total = all.filter((p) => (p.section || 'Other') === name).length;
      blocks.push(h('h3', { class: 'items__section', tabindex: '-1', 'data-section': name }, name, h('span', { class: 'items__count' }, plural(total, 'product'))));
      // data-n="1" lets the stylesheet lay a one-product section out as a single line (see "A product tile").
      blocks.push(h('ul', { class: 'items', 'data-n': String(Math.min(group.length, 2)) }, group.map((item) => productRow(item, store))));
    }
  }
  // The entrance plays on a first load or a page change, not while searching, filtering or flipping a switch.
  const paintKey = String(state.productPage);
  const entering = list.dataset.painted !== paintKey;
  list.dataset.painted = paintKey;
  keepFocus(() => list.replaceChildren(...blocks));
  if (entering) playEnter(list, '.items__section, .product');
}

// A row of section links above the list. The menu is split over pages, so a link first moves to the page
// where its section starts, then scrolls to the section's title. Only shown in menu order (a sorted list has
// no section titles) and when there is more than one section to jump between.
function renderJump(items, inMenuOrder) {
  const nav = $('products-jump');
  const counts = new Map();
  items.forEach((p) => { const key = p.section || 'Other'; counts.set(key, (counts.get(key) ?? 0) + 1); });
  show(nav, inMenuOrder && counts.size > 1);
  if (!inMenuOrder || counts.size < 2) { nav.replaceChildren(); return; }
  nav.replaceChildren(...[...counts].map(([name, n]) => h('button', {
    class: 'jump__chip', type: 'button', 'data-focus-key': `jump:${name}`,
    onclick: () => {
      const first = items.findIndex((p) => (p.section || 'Other') === name);
      state.productPage = Math.floor(first / PRODUCTS_PER_PAGE) + 1;
      renderProducts(currentStore());
      const title = [...$('product-list').querySelectorAll('.items__section')].find((el) => el.dataset.section === name);
      if (!title) return;
      title.scrollIntoView({ behavior: 'smooth', block: 'start' });
      title.focus({ preventScroll: true });
    },
  }, name, h('span', { class: 'jump__count' }, String(n)))));
}

/** One-shot entrance for freshly painted content: each tile rises in a beat after the one before it. */
function playEnter(container, selector) {
  container.querySelectorAll(selector).forEach((el, i) => {
    el.style.animationDelay = `${Math.min(i, 10) * 20}ms`;
    el.classList.add('is-entering');
  });
}

const bone = (w, h2, extra = '') => h('span', { class: 'bone', style: `width:${w};height:${h2};${extra}` });

// What shows while a menu loads: placeholders shaped like the real thing (a section title, then tiles).
function itemSkeletons(n, withThumb) {
  if (!withThumb) {
    return h('div', { class: 'items items--wide', 'aria-hidden': 'true' }, Array.from({ length: n }, () => h('div', { class: 'addon item--skeleton' },
      h('div', {}, bone('55%', '16px'), bone('35%', '13px', 'margin-top:8px')),
      bone('64px', '16px', 'justify-self:end'))));
  }
  const tile = () => h('div', { class: 'tile-skel' },
    h('span', { class: 'bone bone--thumb' }),
    h('div', { class: 'tile-skel__body' }, bone('70%', '16px'), bone('45%', '13px'),
      h('div', { class: 'tile-skel__prices' }, bone('86px', '24px', 'border-radius:999px'), bone('86px', '24px', 'border-radius:999px'))),
    h('div', { class: 'tile-skel__foot' }, bone('96px', '24px', 'border-radius:999px'), bone('58px', '32px', 'border-radius:10px')));
  return h('div', { 'aria-hidden': 'true' },
    h('div', { class: 'items__section' }, bone('150px', '22px'), bone('72px', '22px', 'border-radius:999px')),
    h('div', { class: 'items' }, Array.from({ length: n }, tile)));
}

function priceBlock(item) {
  const sizes = sizeOptions(item);
  if (sizes) return sizes.map((o) => h('span', { class: 'price-chip' }, o.name, h('b', {}, peso(o.price))));
  return [h('span', { class: 'price' }, peso(item.price))];
}

function subLine(item, withSection) {
  return [withSection ? item.section : null, ...(Array.isArray(item.tags) ? item.tags : []), item.description]
    .filter(Boolean).join(' · ');
}

function productRow(item, store, withSection = false) {
  const soldOut = item.available === false;
  const name = item.name || 'Unnamed product';
  const sub = subLine(item, withSection);
  const stock = h('input', {
    type: 'checkbox', role: 'switch', checked: !soldOut, 'data-focus-key': `stock:${item.id}`,
    'aria-label': `${name} in stock`,
    onchange: (e) => setAvailable(item, e.target.checked, e.target),
  });
  return h('li', { class: `product${soldOut ? ' is-soldout' : ''}` },
    productThumb(item, store),
    h('div', { class: 'product__body' },
      h('p', { class: 'product__name' }, h('span', {}, name), soldOut ? h('span', { class: 'pill pill--soldout' }, 'Sold out') : null),
      sub ? h('p', { class: 'product__sub' }, sub) : null),
    h('div', { class: 'product__prices' }, priceBlock(item)),
    h('div', { class: 'product__controls' },
      h('label', { class: 'switch', title: soldOut ? 'Sold out: turn on when it is back' : 'In stock: turn off when it sells out' }, stock, h('span', { class: 'switch__text', 'aria-hidden': 'true' }, soldOut ? 'Sold out' : 'In stock')),
      h('button', { class: 'btn btn--secondary btn--sm', type: 'button', 'data-focus-key': `edit:${item.id}`, onclick: () => openProductForm(item) },
        icon('edit'), h('span', { class: 'btn__label' }, 'Edit')),
      h('button', {
        class: 'icon-btn icon-btn--danger', type: 'button', 'data-focus-key': `delete:${item.id}`,
        'aria-label': `Delete ${name}`, title: 'Delete', onclick: () => deleteProduct(item),
      }, icon('trash'))));
}

async function setAvailable(item, available, input) {
  const store = currentStore();
  if (!store) return;
  input.disabled = true;
  try {
    // The list updates at once (Firestore shows its own write straight away).
    await updateDoc(doc(db, 'stores', store.id, 'menu', item.id), { available, updatedAt: serverTimestamp() });
    toast(available ? `${item.name} is back in stock.` : `${item.name} is marked sold out.`);
  } catch (err) {
    input.checked = !available;
    toast(friendly(err), 'error');
  } finally {
    input.disabled = false;
  }
}

async function deleteProduct(item) {
  const store = currentStore();
  if (!store) return;
  const ok = await confirmBox({
    title: `Delete ${item.name || 'this product'}?`,
    text: `It disappears from ${store.name || 'the store'}'s menu in the app. This can't be undone.`,
  });
  if (!ok) return;
  try {
    await deleteDoc(doc(db, 'stores', store.id, 'menu', item.id));
    if (item.image?.id) await deleteDoc(doc(db, 'stores', store.id, 'images', item.image.id)).catch(() => {});
    toast(`Deleted ${item.name}.`);
  } catch (err) {
    toast(friendly(err), 'error');
  }
}

// ---------------------------------------------------------------- add-ons
// Extras offered with a store's orders, kept as one list on the store itself.

$('af-q').addEventListener('input', (e) => { state.addonFilter.q = e.target.value; renderAddons(currentStore()); });
$('af-group').addEventListener('change', (e) => { state.addonFilter.group = e.target.value; renderAddons(currentStore()); });
for (const id of ['addons-clear', 'addons-nomatch-clear']) {
  $(id).addEventListener('click', () => {
    Object.assign(state.addonFilter, { q: '', group: '' });
    $('af-q').value = '';
    renderAddons(currentStore());
    $('af-q').focus();
  });
}

function renderAddons(store) {
  const list = $('addon-list');
  if (!store) {
    for (const id of ['addons-toolbar', 'addons-results', 'addons-empty', 'addons-nomatch']) show($(id), false);
    list.replaceChildren(itemSkeletons(4, false));
    list.classList.add('skeleton');
    return;
  }
  list.classList.remove('skeleton');
  const f = state.addonFilter;
  const addons = addonsOf(store);
  f.group = fillSelect($('af-group'), [['', 'All groups'], ...uniq(addons.map((a) => a.group || 'Other')).map((g) => [g, g])], f.group);
  const narrowed = !!(f.q.trim() || f.group);

  // Grouped, in the order each group first appears; `index` is the place in the saved list.
  const groups = new Map();
  let shown = 0;
  addons.forEach((a, index) => {
    const key = a.group || 'Other';
    if (f.group && key !== f.group) return;
    if (!matchesText(`${a.name} ${key}`, f.q)) return;
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push({ ...a, index });
    shown++;
  });

  show($('addons-toolbar'), addons.length > 0);
  show($('addons-results'), addons.length > 0);
  show($('addons-empty'), addons.length === 0);
  show($('addons-nomatch'), addons.length > 0 && shown === 0);
  show($('addons-clear'), narrowed);
  $('addons-count').replaceChildren(...(narrowed
    ? [h('b', {}, String(shown)), ` of ${plural(addons.length, 'add-on')} match`]
    : [h('b', {}, String(addons.length)), addons.length === 1 ? ' add-on' : ' add-ons']));

  const blocks = [];
  for (const [group, items] of groups) {
    const total = addons.filter((a) => (a.group || 'Other') === group).length;
    blocks.push(h('h3', { class: 'items__section' }, group, h('span', { class: 'items__count' }, plural(total, 'add-on'))));
    blocks.push(h('ul', { class: 'items items--wide' }, items.map((a) => h('li', { class: 'addon' },
      h('p', { class: 'addon__name' }, a.name),
      h('span', { class: 'price' }, peso(a.price)),
      h('div', { class: 'product__controls' },
        h('button', { class: 'btn btn--secondary btn--sm', type: 'button', 'data-focus-key': `addon-edit:${a.index}`, onclick: () => openAddonForm(a.index) },
          icon('edit'), h('span', { class: 'btn__label' }, 'Edit')),
        h('button', {
          class: 'icon-btn icon-btn--danger', type: 'button', 'aria-label': `Delete ${a.name}`, title: 'Delete',
          onclick: () => deleteAddon(a.index, a.name),
        }, icon('trash')))))));
  }
  keepFocus(() => list.replaceChildren(...blocks));
}

/** Saves the store's whole add-on list (they are one list on the store). */
async function saveAddons(storeId, next) {
  await updateDoc(doc(db, 'stores', storeId), { addons: next });
}

async function deleteAddon(index, name) {
  const store = currentStore();
  if (!store) return;
  const ok = await confirmBox({
    title: `Delete ${name}?`,
    text: `Customers can no longer add it to orders at ${store.name || 'this store'}.`,
  });
  if (!ok) return;
  try {
    const current = addonsOf(state.stores.find((x) => x.id === store.id));
    await saveAddons(store.id, current.filter((_, i) => i !== index));
    toast(`Deleted ${name}.`);
  } catch (err) {
    toast(friendly(err), 'error');
  }
}

// ---- the add-on form

const aform = $('addon-form');
const adialog = $('addon-dialog');
let editingAddon = null;     // index being edited, or null for a new one
let addonStart = '';

setupModal(adialog, { dirty: () => snapshot(aform) !== addonStart });
clearOnInput(aform);

function openAddonForm(index) {
  const store = currentStore();
  if (!store) return;
  const current = addonsOf(store);
  editingAddon = index;
  const item = index === null ? null : current[index];
  aform.reset();
  clearErrors(aform);
  show($('addon-form-error'), false);
  $('addon-dialog-title').textContent = item ? 'Edit add-on' : 'Add an add-on';
  $('addon-dialog-store').textContent = store.name || '';
  setLabel($('addon-save'), item ? 'Save changes' : 'Add add-on');
  $('a-groups').replaceChildren(...uniq(current.map((a) => a.group)).map((g) => new Option(g)));
  $('a-name').value = item?.name ?? '';
  $('a-group').value = item?.group ?? '';
  $('a-price').value = item ? numberOr(item.price) : '';
  addonStart = snapshot(aform);
  openModal(adialog, $('a-name'));
}

aform.addEventListener('submit', async (e) => {
  e.preventDefault();
  clearErrors(aform);
  show($('addon-form-error'), false);
  const store = currentStore();
  if (!store) return;
  const name = $('a-name').value.trim();
  const group = $('a-group').value.trim();
  const priceText = $('a-price').value.trim();
  const price = Number(priceText);
  const current = addonsOf(store);

  if (!name) return fieldError('a-name', 'Give the add-on a name.');
  if (!group) return fieldError('a-group', 'Choose or type a group, like Toppings.');
  if (priceText === '' || !Number.isInteger(price) || price < 0 || price > 100000) {
    return fieldError('a-price', 'Enter the price in whole pesos, like 15.');
  }
  const same = (a) => (a.name || '').toLowerCase() === name.toLowerCase() && (a.group || '').toLowerCase() === group.toLowerCase();
  if (current.some((a, i) => i !== editingAddon && same(a))) {
    return fieldError('a-name', `${group} already has an add-on called ${name}.`);
  }

  const entry = { group, name, price };
  const next = editingAddon === null ? [...current, entry] : current.map((a, i) => (i === editingAddon ? entry : a));
  const submit = $('addon-save');
  setBusy(submit, true, 'Saving…');
  try {
    await saving($('addon-form-error'), () => saveAddons(store.id, next));
    adialog.close();
    toast(editingAddon === null ? `Added ${name}.` : `Saved ${name}.`);
  } catch (err) {
    $('addon-form-error').textContent = friendly(err);
    show($('addon-form-error'), true);
  } finally {
    setBusy(submit, false);
  }
});

// ---------------------------------------------------------------- pictures: shrink before saving
// Store pictures go right in the store document as a data URL; product
// pictures go in stores/{id}/images as bytes. Either way they are shrunk first:
// a document may not pass 1 MiB, and the app downloads every store at once.

async function shrink(file) {
  const bitmap = await createImageBitmap(file, { imageOrientation: 'from-image' });
  let scale = Math.min(1, MAX_SIDE / Math.max(bitmap.width, bitmap.height));
  for (let pass = 0; pass < 5; pass++) {
    const w = Math.max(1, Math.round(bitmap.width * scale));
    const hgt = Math.max(1, Math.round(bitmap.height * scale));
    const canvas = document.createElement('canvas');
    canvas.width = w;
    canvas.height = hgt;
    canvas.getContext('2d').drawImage(bitmap, 0, 0, w, hgt);
    for (const quality of [0.85, 0.7, 0.55, 0.4]) {
      let url = canvas.toDataURL('image/webp', quality);
      if (!url.startsWith('data:image/webp')) {
        // A browser without WebP: JPEG has no see-through, so paint white behind.
        const flat = document.createElement('canvas');
        flat.width = w;
        flat.height = hgt;
        const fctx = flat.getContext('2d');
        fctx.fillStyle = '#fff';
        fctx.fillRect(0, 0, w, hgt);
        fctx.drawImage(canvas, 0, 0);
        url = flat.toDataURL('image/jpeg', quality);
      }
      if (url.length <= MAX_CHARS) { bitmap.close(); return { url, w, h: hgt }; }
    }
    scale *= 0.75;
  }
  bitmap.close();
  throw new Error('too-big');
}

const kb = (bytes) => `${Math.max(1, Math.round(bytes / 1024))} KB`;

/** Reads a picked file into a small picture, or explains why it can't. */
async function pickPicture(input, note) {
  const file = input.files[0];
  if (!file) return null;
  note.classList.remove('is-error');
  if (!file.type.startsWith('image/')) {
    note.textContent = 'That file is not a picture. Choose a JPG, PNG or WebP.';
    note.classList.add('is-error');
    input.value = '';
    return null;
  }
  note.textContent = 'Preparing the picture…';
  try {
    return await shrink(file);
  } catch {
    note.textContent = "Couldn't use that picture. Try another one.";
    note.classList.add('is-error');
    input.value = '';
    return null;
  }
}

// ---------------------------------------------------------------- the product form

const pform = $('product-form');
const pdialog = $('product-dialog');
let editingItem = null;      // the product being edited, or null for a new one
let newItemId = null;        // a new product's id, kept across retries
let pPicture = null;         // a picture picked just now: {bytes, type, w, h, url}
let pPictureCleared = false; // the current picture was removed
let productStart = '';

const productExtra = () => `|${pPicture?.url ?? ''}|${pPictureCleared}`;
setupModal(pdialog, { dirty: () => snapshot(pform, productExtra()) !== productStart });
clearOnInput(pform);

let pSizes = [];   // the sizes list as typed: [{name, price}]
let pGroups = [];  // the choice groups as typed: [{name, mode, max, options: [{name, price}], defaultIndex}]

/** A typed whole-peso amount (up to 100,000), or NaN. */
const wholeOrNaN = (v) => {
  const text = String(v ?? '').trim();
  const n = Number(text);
  return text !== '' && Number.isInteger(n) && n >= 0 && n <= 100000 ? n : NaN;
};

for (const r of pform.elements.pricing) r.addEventListener('change', syncSizeFields);
function syncSizeFields() {
  const sizes = pform.elements.pricing.value === 'sizes';
  if (sizes && !pSizes.length) {
    pSizes = [{ name: 'Medium', price: '' }, { name: 'Large', price: '' }];
    renderSizes();
  }
  show($('p-single'), !sizes);
  show($('p-sizes'), sizes);
  show($('p-add-size'), sizes);
}

function renderSizes() {
  $('p-sizes').replaceChildren(...pSizes.map((s, i) => h('div', { class: 'row-edit' },
    h('input', {
      class: 'input', value: s.name, maxlength: '40', placeholder: 'e.g. Medium', 'aria-label': `Size ${i + 1} name`,
      oninput: (e) => { s.name = e.target.value; },
    }),
    h('div', { class: 'money' }, h('span', { class: 'money__sign', 'aria-hidden': 'true' }, '₱'),
      h('input', {
        class: 'input', type: 'number', min: '0', step: '1', inputmode: 'numeric', value: String(s.price ?? ''),
        'aria-label': `Size ${i + 1} price`, oninput: (e) => { s.price = e.target.value; },
      })),
    h('button', {
      class: 'icon-btn', type: 'button', 'aria-label': `Remove size ${s.name || i + 1}`,
      onclick: () => { pSizes.splice(i, 1); renderSizes(); updateProductPreview(); },
    }, '✕'))));
}

$('p-add-size').addEventListener('click', () => {
  pSizes.push({ name: '', price: '' });
  renderSizes();
  $('p-sizes').lastElementChild?.querySelector('input')?.focus();
});

const MODES = [['required', 'Customer must pick one'], ['optional', 'Pick one, optional'], ['many', 'Pick up to…'], ['some', 'Pick at least one, up to…']];

function renderGroups() {
  $('p-groups').replaceChildren(...pGroups.map((g, gi) => {
    const single = g.mode !== 'many' && g.mode !== 'some';
    const label = g.name || 'this group';
    return h('div', { class: 'group-card' },
      h('div', { class: 'group-card__head' },
        h('input', {
          class: 'input', value: g.name, maxlength: '40', placeholder: 'e.g. Sugar',
          'aria-label': `Choice group ${gi + 1} name`, oninput: (e) => { g.name = e.target.value; },
        }),
        h('select', {
          class: 'select', 'aria-label': `How customers pick in ${label}`,
          onchange: (e) => { g.mode = e.target.value; renderGroups(); updateProductPreview(); },
        }, ...MODES.map(([v, l]) => h('option', { value: v, selected: g.mode === v }, l))),
        h('button', {
          class: 'icon-btn', type: 'button', 'aria-label': `Remove ${label}`,
          onclick: () => { pGroups.splice(gi, 1); renderGroups(); updateProductPreview(); },
        }, '✕')),
      single ? null : h('label', { class: 'group-card__max' }, 'Up to',
        h('input', {
          class: 'input input--short', type: 'number', min: '1', step: '1', inputmode: 'numeric',
          value: String(g.max ?? 2), oninput: (e) => { g.max = e.target.value; },
        }), 'choices'),
      h('div', { class: 'rows' }, ...g.options.map((o, oi) => h('div', { class: 'row-edit row-edit--choice' },
        single
          ? h('label', { class: 'default' }, h('input', {
            type: 'radio', name: `default-${gi}`, checked: g.defaultIndex === oi,
            onchange: () => { g.defaultIndex = oi; },
          }), 'Default')
          : h('span'),
        h('input', {
          class: 'input', value: o.name, maxlength: '40', placeholder: 'e.g. 50%',
          'aria-label': `Choice ${oi + 1} in ${label}`,
          oninput: (e) => { o.name = e.target.value; },
        }),
        h('div', { class: 'money' }, h('span', { class: 'money__sign', 'aria-hidden': 'true' }, '₱'),
          h('input', {
            class: 'input', type: 'number', min: '0', step: '1', inputmode: 'numeric', value: String(o.price ?? 0),
            'aria-label': `Extra price for ${o.name || `choice ${oi + 1}`}`, oninput: (e) => { o.price = e.target.value; },
          })),
        h('button', {
          class: 'icon-btn', type: 'button', 'aria-label': `Remove ${o.name || 'this choice'}`,
          onclick: () => {
            g.options.splice(oi, 1);
            // The default stays on the same choice, or goes with it.
            if (g.defaultIndex === oi) g.defaultIndex = null;
            else if (g.defaultIndex > oi) g.defaultIndex -= 1;
            renderGroups();
          },
        }, '✕')))),
      h('button', {
        class: 'btn btn--secondary btn--sm', type: 'button',
        onclick: () => { g.options.push({ name: '', price: 0 }); renderGroups(); },
      }, 'Add choice'));
  }));
  syncCopyButton();
}

$('p-add-group').addEventListener('click', () => {
  pGroups.push({ name: '', mode: 'optional', max: 2, options: [{ name: '', price: 0 }], defaultIndex: null });
  renderGroups();
  $('p-groups').lastElementChild?.querySelector('input')?.focus();
});

function syncCopyButton() {
  const section = $('p-section').value.trim();
  $('p-copy-section').textContent = section;
  const others = state.menu.items.some((i) => i.section === section && i.id !== editingItem?.id);
  show($('p-copy-groups'), !!section && others && pGroups.length > 0);
}
$('p-section').addEventListener('input', syncCopyButton);

/** The choice groups as they will be saved; throws with a message for the form. */
const builtGroups = () => pGroups.map((g) => buildChoiceGroup({
  ...g, options: g.options.map((o) => ({ name: o.name, price: String(o.price ?? '').trim() === '' ? 0 : wholeOrNaN(o.price) })),
}));

$('p-copy-groups').addEventListener('click', async () => {
  const store = currentStore();
  if (!store) return;
  clearErrors(pform);
  const section = $('p-section').value.trim();
  let writes;
  try {
    writes = copyGroupsToSection(state.menu.items, section, builtGroups(), editingItem?.id);
  } catch (err) {
    return fieldError($('p-groups'), err.message);
  }
  if (!writes.length) return;
  const names = pGroups.map((g) => g.name.trim()).join(', ');
  const ok = await confirmBox({
    title: `Copy to ${plural(writes.length, 'product')}?`,
    text: `Every product in ${section} gets these choice groups (${names}), replacing its own. Sizes stay as they are.`,
    ok: 'Copy', icon: 'edit',
  });
  if (!ok) return;
  const btn = $('p-copy-groups');
  setBusy(btn, true, 'Copying…');
  try {
    await saving($('product-form-error'), async () => {
      const batch = writeBatch(db);
      for (const w of writes) {
        batch.update(doc(db, 'stores', store.id, 'menu', w.id), { optionGroups: w.optionGroups, updatedAt: serverTimestamp() });
      }
      await batch.commit();
    });
    toast(`Copied to ${plural(writes.length, 'product')} in ${section}.`);
  } catch (err) {
    $('product-form-error').textContent = friendly(err);
    show($('product-form-error'), true);
  } finally {
    setBusy(btn, false);
  }
});

pform.addEventListener('input', updateProductPreview);

function updateProductPreview() {
  const store = currentStore();
  const name = $('p-name').value.trim() || 'Product name';
  const sizes = pform.elements.pricing.value === 'sizes';
  const fake = {
    name,
    image: editingItem?.image,
    available: $('p-available').checked,
    price: Number($('p-price').value) || 0,
    tags: $('p-sub').value.trim() ? [$('p-sub').value.trim()] : [],
    description: $('p-description').value.trim(),
    optionGroups: sizes && pSizes.length
      ? [{ name: 'Size', options: pSizes.map((o) => ({ name: o.name || 'Size', price: Number(o.price) || 0 })) }]
      : [],
  };
  const choiceNames = pGroups.map((g) => g.name.trim()).filter(Boolean);
  const thumb = productThumb(fake, store, { url: pPicture?.url, cleared: pPictureCleared });
  thumb.dataset.preview = '1';
  const sub = subLine(fake);
  $('pv-product').className = `app-product${fake.available ? '' : ' is-soldout'}`;
  $('pv-product').replaceChildren(thumb, h('div', { class: 'app-product__body' },
    h('p', { class: 'app-product__name' }, name),
    sub ? h('p', { class: 'app-product__sub' }, sub) : null,
    choiceNames.length ? h('p', { class: 'app-product__sub' }, `Choices: ${choiceNames.join(', ')}`) : null,
    h('div', { class: 'app-product__prices' }, priceBlock(fake),
      fake.available ? null : h('span', { class: 'pill pill--soldout' }, 'Sold out'))));

  // The picture field's own preview.
  const box = $('p-preview');
  const small = productThumb(fake, store, { url: pPicture?.url, cleared: pPictureCleared });
  small.dataset.preview = '1';
  box.className = small.className + ' picker__preview picker__preview--photo';
  box.style.cssText = small.style.cssText;
  box.replaceChildren(...small.childNodes);
  const hasPicture = !!pPicture || (!!editingItem?.image?.id && !pPictureCleared);
  show($('p-image-remove'), hasPicture);
  setLabel($('p-image-choose').closest('.btn'), hasPicture ? 'Change photo' : 'Choose photo');
}

function openProductForm(item) {
  const store = currentStore();
  if (!store) return;
  editingItem = item;
  newItemId = item ? null : doc(collection(db, 'stores', store.id, 'menu')).id;
  if (pPicture?.url) URL.revokeObjectURL(pPicture.url);
  pPicture = null;
  pPictureCleared = false;
  pform.reset();
  clearErrors(pform);
  show($('product-form-error'), false);
  $('product-dialog-title').textContent = item ? 'Edit product' : 'Add a product';
  $('product-dialog-store').textContent = store.name || '';
  setLabel($('product-save'), item ? 'Save changes' : 'Add product');

  const items = state.menu.items;
  // Section suggestions: the store's own sections.
  $('p-sections').replaceChildren(...uniq(items.map((p) => p.section)).map((s) => new Option(s)));

  const pricing = pricingOf(item);
  $('p-name').value = item?.name ?? '';
  $('p-section').value = item?.section ?? (state.productFilter.section || '');
  $('p-sub').value = Array.isArray(item?.tags) ? item.tags[0] ?? '' : '';
  $('p-description').value = item?.description ?? '';
  // A lone size opens as One price: the form can't save a single size.
  pform.elements.pricing.value = pricing.mode;
  $('p-price').value = pricing.price;
  pSizes = pricing.sizes.map((o) => ({ name: String(o?.name ?? ''), price: Number.isInteger(o?.price) ? o.price : '' }));
  renderSizes();
  pGroups = (item ? choiceGroupsOf(item) : []).map(formGroup);
  renderGroups();
  $('p-available').checked = item ? item.available !== false : true;
  $('p-order').value = item ? numberOr(item.order) : '';
  $('p-order').placeholder = String(items.reduce((mx, p) => Math.max(mx, numberOr(p.order)), -1) + 1);
  $('p-image').value = '';
  $('p-image-note').textContent = 'A square photo works best. It is shrunk to under 100 KB.';
  $('p-image-note').classList.remove('is-error');
  syncSizeFields();
  updateProductPreview();
  productStart = snapshot(pform, productExtra());
  openModal(pdialog, $('p-name'));
}

$('p-image').addEventListener('change', async (e) => {
  const note = $('p-image-note');
  const shrunk = await pickPicture(e.target, note);
  if (!shrunk) return;
  const type = shrunk.url.slice(5, shrunk.url.indexOf(';'));
  const bytes = Uint8Array.from(atob(shrunk.url.slice(shrunk.url.indexOf(',') + 1)), (c) => c.charCodeAt(0));
  if (pPicture?.url) URL.revokeObjectURL(pPicture.url);
  pPicture = { bytes, type, w: shrunk.w, h: shrunk.h, url: URL.createObjectURL(new Blob([bytes], { type })) };
  pPictureCleared = false;
  note.textContent = `Photo ready (${kb(bytes.length)}).`;
  updateProductPreview();
});

$('p-image-remove').addEventListener('click', () => {
  if (pPicture?.url) URL.revokeObjectURL(pPicture.url);
  pPicture = null;
  pPictureCleared = true;
  $('p-image').value = '';
  $('p-image-note').textContent = 'No photo. The app shows the store colour with the first letter.';
  $('p-image-note').classList.remove('is-error');
  updateProductPreview();
});

/** A whole-peso amount from a field, or null if it isn't one. */
const pesos = (id) => {
  const text = $(id).value.trim();
  const n = Number(text);
  return text !== '' && Number.isInteger(n) && n >= 0 && n <= 100000 ? n : null;
};

pform.addEventListener('submit', async (e) => {
  e.preventDefault();
  clearErrors(pform);
  show($('product-form-error'), false);
  const store = currentStore();
  if (!store) return;

  const name = $('p-name').value.trim();
  const section = $('p-section').value.trim();
  const sub = $('p-sub').value.trim();
  const description = $('p-description').value.trim();
  const sizes = pform.elements.pricing.value === 'sizes';
  const orderText = $('p-order').value.trim();
  const order = orderText === '' ? Number($('p-order').placeholder) : Number(orderText);

  if (!name) return fieldError('p-name', 'Give the product a name.');
  if (!section) return fieldError('p-section', 'Choose or type a section, like Premium.');
  let price;
  const optionGroups = [];
  if (sizes) {
    let size;
    try {
      size = sizeGroup(pSizes.map((o) => ({ name: o.name, price: wholeOrNaN(o.price) })));
    } catch (err) {
      return fieldError($('p-sizes'), err.message);
    }
    if (!size) return fieldError($('p-sizes').querySelector('input') ?? $('p-add-size'), 'Add at least two sizes, or choose One price.');
    price = Math.min(...size.options.map((o) => o.price));
    optionGroups.push(size);
  } else {
    price = pesos('p-price');
    if (price === null) return fieldError('p-price', 'Enter the price in whole pesos, like 65.');
  }
  try {
    optionGroups.push(...builtGroups());
    if (optionGroups.length > MAX_GROUPS) throw new Error(`A product can have at most ${MAX_GROUPS} option groups.`);
  } catch (err) {
    return fieldError($('p-groups'), err.message);
  }
  if (!Number.isInteger(order) || order < 0) return fieldError('p-order', 'Position must be a whole number, 0 or higher.');

  const sid = store.id;
  const itemId = editingItem?.id ?? newItemId;
  const data = { name, price, section, order, available: $('p-available').checked, updatedAt: serverTimestamp() };
  if (description) data.description = description;
  if (sub) data.tags = [sub];
  if (optionGroups.length) data.optionGroups = optionGroups;

  const submit = $('product-save');
  setBusy(submit, true, 'Saving…');
  let newImageId = null;
  try {
    await saving($('product-form-error'), async () => {
      if (pPicture) {
        newImageId = doc(collection(db, 'stores', sid, 'images')).id;
        await setDoc(doc(db, 'stores', sid, 'images', newImageId), {
          data: Bytes.fromUint8Array(pPicture.bytes), type: pPicture.type, w: pPicture.w, h: pPicture.h,
          alt: name.slice(0, 160), createdAt: serverTimestamp(),
        });
        data.image = { id: newImageId, w: pPicture.w, h: pPicture.h, alt: name.slice(0, 160) };
        // Keep it: the list can show it without downloading it again.
        rememberPicture(sid, newImageId, URL.createObjectURL(new Blob([pPicture.bytes], { type: pPicture.type })));
      } else if (editingItem?.image && !pPictureCleared) {
        data.image = { ...editingItem.image, alt: name.slice(0, 160) };
      }
      await setDoc(doc(db, 'stores', sid, 'menu', itemId), data);
      // The old picture is no longer used.
      const oldId = editingItem?.image?.id;
      if (oldId && oldId !== data.image?.id) await deleteDoc(doc(db, 'stores', sid, 'images', oldId)).catch(() => {});
    });
    const wasEdit = !!editingItem;
    pdialog.close();
    toast(wasEdit ? `Saved ${name}.` : `Added ${name} to the menu.`);
  } catch (err) {
    if (newImageId) await deleteDoc(doc(db, 'stores', sid, 'images', newImageId)).catch(() => {});
    $('product-form-error').textContent = friendly(err);
    show($('product-form-error'), true);
  } finally {
    setBusy(submit, false);
  }
});

// ================================================================ the store form

const form = $('store-form');
const sdialog = $('store-dialog');
let editingId = null;       // id of the store in the form, or null for a new one
let imageData = null;       // data URL to show/save, or null for none
let imageChanged = false;   // true once the picture was picked or removed
let storeStart = '';

let hoursState = [];   // the seven rows of the hours editor
const DAY_LABEL = { mon: 'Mon', tue: 'Tue', wed: 'Wed', thu: 'Thu', fri: 'Fri', sat: 'Sat', sun: 'Sun' };

function renderHours() {
  $('f-hours').replaceChildren(...hoursState.map((r) => h('div', { class: 'hours__row' },
    h('span', { class: 'hours__day' }, DAY_LABEL[r.day]),
    h('label', { class: 'hours__closed' }, h('input', {
      type: 'checkbox', checked: r.closed,
      onchange: (e) => {
        r.closed = e.target.checked;
        if (!r.closed && !r.open && !r.close) { r.open = '08:00'; r.close = '20:00'; }
        renderHours();
      },
    }), 'Closed'),
    h('input', {
      class: 'input', type: 'time', value: r.open, disabled: r.closed, 'aria-label': `${DAY_LABEL[r.day]} opens`,
      oninput: (e) => { r.open = e.target.value; },
    }),
    h('input', {
      class: 'input', type: 'time', value: r.close, disabled: r.closed, 'aria-label': `${DAY_LABEL[r.day]} closes`,
      oninput: (e) => { r.close = e.target.value; },
    }))));
}

$('f-hours-copy').addEventListener('click', () => {
  const mon = hoursState[0];
  hoursState = hoursState.map((r) => ({ ...r, open: mon.open, close: mon.close, closed: mon.closed }));
  renderHours();
});

/** A typed whole number in [min, max]; null when empty; NaN when wrong. */
const wholeIn = (id, min, max) => {
  const text = $(id).value.trim();
  if (text === '') return null;
  const n = Number(text);
  return Number.isInteger(n) && n >= min && n <= max ? n : NaN;
};

const storeExtra = () => `|${imageData ?? ''}|${JSON.stringify(mapChoices)}`;
setupModal(sdialog, { dirty: () => snapshot(form, storeExtra()) !== storeStart });
clearOnInput(form);

for (const [key, [label, from, to]] of Object.entries(TILES)) {
  const chip = h('span', { class: 'swatch__chip', style: `--tile-from:${from};--tile-to:${to}` }, icon('check'));
  $('swatches').append(h('label', { class: 'swatch' },
    h('input', { type: 'radio', name: 'tile', value: key }), chip, h('span', { class: 'swatch__name' }, label)));
}

const chosenTile = () => form.elements.tile.value || 'royal';
const chosenCategories = () => {
  const v = form.elements.cats.value;
  return v === 'Both' ? ['Food', 'Beverages'] : v ? [v] : [];
};

function setImage(data, changed) {
  imageData = data;
  imageChanged = changed;
  const note = $('image-note');
  note.classList.remove('is-error');
  note.textContent = data
    ? `Picture ready (${kb(data.length * 0.75)}).`
    : 'No picture. The app shows the tile colour with the first letter. A logo works best.';
  show($('image-remove'), !!data);
  setLabel($('f-image-choose').closest('.btn'), data ? 'Change picture' : 'Choose picture');
  updateStorePreview();
}

$('f-image').addEventListener('change', async (e) => {
  const shrunk = await pickPicture(e.target, $('image-note'));
  if (shrunk) setImage(shrunk.url, true);
});
$('image-remove').addEventListener('click', () => {
  $('f-image').value = '';
  setImage(null, true);
});

function updateStorePreview() {
  const name = $('f-name').value.trim() || 'Store name';
  paintTile($('f-image-preview'), chosenTile(), name, imageData);
  // The app shows one card per category: two for a store that sells both.
  const cats = chosenCategories();
  const labels = cats.length ? cats : [''];
  const cards = $('pv-cards');
  cards.style.setProperty('--cards', String(labels.length));
  cards.replaceChildren(...labels.map((label) => {
    const tile = h('div', { class: 'tile' });
    paintTile(tile, chosenTile(), name, imageData);
    return h('div', { class: 'app-card' }, tile, h('p', { class: 'app-card__name' }, name),
      h('p', { class: 'app-card__cat' }, ...categoryIcons(label), label || 'Pick what it sells'));
  }));
  const note = $('f-note').value.trim();
  $('pv-note').textContent = note;
  show($('pv-note-box'), !!note);
}

form.addEventListener('input', (e) => {
  if (e.target.id === 'f-note') countNote();
  updateStorePreview();
});
for (const r of form.elements.cats) r.addEventListener('change', renderCatMap);

function countNote() {
  $('f-note-count').textContent = `${$('f-note').value.length} / 200`;
}

// ---- which card each menu section is on (only for a store with both)

let mapNames = [];          // section and group names of the store being edited; null while loading
let mapChoices = {};        // name -> 'Food' | 'Beverages' | '' (both)
let mapGroups = new Set();  // names that are only add-on groups

function renderCatMap() {
  const both = chosenCategories().length === 2;
  show($('cat-map'), both);
  if (!both) return;
  const rows = $('cat-map-rows');
  if (mapNames === null) {
    rows.replaceChildren(h('p', { class: 'field__hint' }, 'Loading the menu…'));
    $('cat-map-note').textContent = '';
    return;
  }
  rows.replaceChildren(...mapNames.map((name) => {
    const select = h('select', { class: 'input select', 'aria-label': `Card for ${name}` },
      new Option('Both cards', ''), new Option('Food', 'Food'), new Option('Beverages', 'Beverages'));
    select.value = mapChoices[name] ?? '';
    select.addEventListener('change', () => { mapChoices[name] = select.value; });
    return h('div', { class: 'catmap__row' },
      h('span', { class: 'catmap__name' }, name, h('span', { class: 'catmap__kind' }, mapGroups.has(name) ? 'Add-on group' : 'Menu section')),
      select);
  }));
  $('cat-map-note').textContent = mapNames.length
    ? 'Anything left on "Both cards" shows on both.'
    : editingId ? 'No menu sections yet. Add products, then come back to sort them.' : 'Add products after saving, then edit the store to sort its sections.';
}

/** The menu sections and add-on groups of a store, for the list above. */
async function loadMapNames(store) {
  mapChoices = { ...(store.sectionCategories ?? {}) };
  const fromAddons = uniq(addonsOf(store).map((a) => (typeof a?.group === 'string' ? a.group.trim() : '')));
  const finish = (sections) => {
    const clean = uniq(sections.map((n) => (typeof n === 'string' ? n.trim() : '')));
    mapGroups = new Set(fromAddons.filter((g) => !clean.includes(g)));
    mapNames = uniq([...clean, ...fromAddons]);
    renderCatMap();
  };
  const m = state.menu;
  if (m.storeId === store.id && m.ready) { finish(m.items.map((i) => i.section)); return; }
  mapNames = null;
  renderCatMap();
  try {
    const menu = await getDocs(collection(db, 'stores', store.id, 'menu'));
    if (editingId !== store.id) return;           // they moved on
    finish(menu.docs.map((d) => d.data().section));
  } catch {
    if (editingId !== store.id) return;
    finish(Object.keys(mapChoices));
  }
}

const nextOrder = () => state.stores.reduce((max, s) => Math.max(max, numberOr(s.order)), 0) + 1;

function openStoreForm(store) {
  editingId = store?.id ?? null;
  form.reset();
  clearErrors(form);
  show($('store-form-error'), false);
  mapNames = [];
  mapChoices = {};
  mapGroups = new Set();
  $('store-dialog-title').textContent = store ? 'Edit store' : 'Add a store';
  setLabel($('store-save'), store ? 'Save changes' : 'Add store');
  show($('store-delete'), !!store);

  $('f-name').value = store?.name ?? '';
  const cats = store ? categoriesOf(store) : [];
  form.elements.cats.value = cats.length === 2 ? 'Both' : cats[0] ?? '';
  form.elements.tile.value = store && TILES[store.tile] ? store.tile : 'royal';
  $('f-order').value = store ? numberOr(store.order) || '' : '';
  $('f-order').placeholder = store ? '' : String(nextOrder());
  $('f-order-hint').textContent = store
    ? '1 is shown first.'
    : `1 is shown first. Leave it empty to put the store at the end (#${nextOrder()}).`;
  $('f-address').value = typeof store?.address === 'string' ? store.address : '';
  $('f-phone').value = typeof store?.phone === 'string' ? store.phone : '';
  $('f-pin').value = pinText(store?.geo);
  $('f-note').value = typeof store?.pickupNote === 'string' ? store.pickupNote : '';
  countNote();
  hoursState = hoursRows(store?.hours);
  renderHours();
  $('f-prep').value = Number.isInteger(store?.prepMinutes) ? store.prepMinutes : '';
  $('f-lead').value = Number.isInteger(store?.leadDays) ? store.leadDays : '';
  $('f-image').value = '';
  setImage(store && validImage(store.image) ? store.image : null, false);
  if (store) loadMapNames(store); else renderCatMap();
  updateStorePreview();
  storeStart = snapshot(form, storeExtra());
  openModal(sdialog, $('f-name'));
}

form.addEventListener('submit', async (e) => {
  e.preventDefault();
  clearErrors(form);
  show($('store-form-error'), false);

  const name = $('f-name').value.trim();
  const categories = chosenCategories();
  const category = categories.join(' and ');
  const orderText = $('f-order').value.trim();
  const order = orderText === '' ? nextOrder() : Number(orderText);

  if (!name) return fieldError('f-name', 'Give the store a name.');
  if (!categories.length) {
    $('f-cats').setAttribute('aria-invalid', 'true');
    return fieldError(form.elements.cats[0], 'Pick Food, Beverages or Both.');
  }
  if (!Number.isInteger(order) || order < 1) return fieldError('f-order', 'Position must be a whole number, 1 or higher.');
  const address = $('f-address').value.trim();
  const phone = $('f-phone').value.trim();
  let geo;
  try {
    geo = parsePin($('f-pin').value);
  } catch (err) {
    return fieldError($('f-pin'), err.message);
  }
  let hours;
  try {
    hours = hoursToMap(hoursState);
  } catch (err) {
    return fieldError($('f-hours'), err.message);
  }
  const prep = wholeIn('f-prep', 1, 240);
  if (Number.isNaN(prep)) return fieldError('f-prep', 'Prep time is a whole number of minutes, 1 to 240.');
  const lead = wholeIn('f-lead', 0, 30);
  if (Number.isNaN(lead)) return fieldError('f-lead', 'Days ahead is a whole number, 0 to 30.');

  const data = { name, category, categories, tile: chosenTile(), order };
  // Where to find the store, shown on its page in the app; empty removes them.
  if (address) data.address = address;
  else if (editingId) data.address = deleteField();
  if (phone) data.phone = phone;
  else if (editingId) data.phone = deleteField();
  if (geo) data.geo = geo;
  else if (editingId) data.geo = deleteField();
  // Pickup: hours (a missing day is closed), prep time, days of notice.
  // Empty removes them.
  if (Object.keys(hours).length) data.hours = hours;
  else if (editingId) data.hours = deleteField();
  if (prep !== null) data.prepMinutes = prep;
  else if (editingId) data.prepMinutes = deleteField();
  if (lead !== null) data.leadDays = lead;
  else if (editingId) data.leadDays = deleteField();
  // Terms shown on the store page ("Before you order"); empty removes them.
  const note = $('f-note').value.trim().replace(/\s+/g, ' ');
  if (note) data.pickupNote = note;
  else if (editingId) data.pickupNote = deleteField();
  // Which card each menu section / add-on group is on (only with both). Start
  // from what is saved, so a menu that hasn't finished loading can't wipe it.
  const saved = editingId ? state.stores.find((x) => x.id === editingId) : null;
  if (categories.length === 2) {
    const sorted = { ...(saved?.sectionCategories ?? {}), ...mapChoices };
    for (const key of Object.keys(sorted)) if (!sorted[key]) delete sorted[key];
    if (Object.keys(sorted).length) data.sectionCategories = sorted;
    else if (editingId) data.sectionCategories = deleteField();
  } else if (editingId) {
    data.sectionCategories = deleteField();
  }
  // A new store gets the picture if one was chosen; an edit changes it only
  // if it was picked again or removed.
  if (editingId) {
    if (imageChanged) data.image = imageData ?? deleteField();
  } else if (imageData) {
    data.image = imageData;
  }

  const submit = $('store-save');
  setBusy(submit, true, 'Saving…');
  try {
    if (editingId) {
      await saving($('store-form-error'), () => updateDoc(doc(db, 'stores', editingId), data));
      sdialog.close();
      toast(`Saved ${name}.`);
    } else {
      let id;
      await saving($('store-form-error'), async () => {
        id = await freeId(slugify(name));
        await setDoc(doc(db, 'stores', id), { ...data, createdAt: serverTimestamp() });
      });
      sdialog.close();
      toast(`Added ${name}. It's in the app now. Next, add its products.`);
      go({ name: 'store', id, tab: 'products' });
    }
  } catch (err) {
    $('store-form-error').textContent = friendly(err);
    show($('store-form-error'), true);
  } finally {
    setBusy(submit, false);
  }
});

$('store-delete').addEventListener('click', async () => {
  const store = state.stores.find((x) => x.id === editingId);
  if (!store) return;
  const ok = await confirmBox({
    title: `Delete ${store.name || 'this store'}?`,
    text: 'It disappears from the QuickServe app straight away. This can\'t be undone.',
    ok: 'Delete store',
  });
  if (!ok) return;
  const btn = $('store-delete');
  setBusy(btn, true, 'Deleting…');
  try {
    await deleteDoc(doc(db, 'stores', store.id));
    sdialog.close();
    toast(`Deleted ${store.name || 'the store'}.`);
    go({ name: 'stores' });
  } catch (err) {
    $('store-form-error').textContent = friendly(err);
    show($('store-form-error'), true);
  } finally {
    setBusy(btn, false);
  }
});

/** The first address from `base`, `base-2`, `base-3`… that no store has. */
async function freeId(base) {
  for (let n = 1; n < 100; n++) {
    const id = n === 1 ? base : `${base.slice(0, 37).replace(/-+$/, '')}-${n}`;
    if (state.stores.some((s) => s.id === id)) continue;
    if (!(await getDoc(doc(db, 'stores', id))).exists()) return id;
  }
  throw new Error('no free id');
}
