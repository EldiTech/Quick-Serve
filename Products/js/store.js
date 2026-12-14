// QuickServe for stores (/store): a store owner signs in with their app
// account and runs their store: orders, menu sold-out switches, settings.
//
// Who may sign in: anyone; who sees a store: an account with a
// members/{storeId}_{uid} document (made in the app with an invite code).
// Every change goes straight to Firestore under the owner rules
// (isMember(storeId)), the same ones the app uses.
//
// Loads only the public Firebase settings, never firebase-config.js.

import { initializeApp } from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-app.js';
import {
  getAuth, onAuthStateChanged, signInWithEmailAndPassword, signOut,
} from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-auth.js';
import {
  getFirestore, collection, doc, getDoc, getDocs, onSnapshot, query, where,
} from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-firestore.js';
import { firebaseConfig, databaseId } from './firebase/firebase-public.js';
import { accountMessage } from './lib/account-errors.js';
import { pickStores, NOT_LINKED } from './lib/owner-stores.js';
import { h, $, show, icon } from './lib/dom.js';
import { mountBoard } from './store/board.js';
import { mountMenu } from './store/menu.js';
import { mountSettings } from './store/settings.js';

const app = initializeApp(firebaseConfig);
const auth = getAuth(app);
const db = getFirestore(app, databaseId);

const STORE_KEY = 'qs-owner-store';
const VIEWS = ['boot', 'problem', 'login', 'unlinked', 'pick', 'store'];
const TABS = ['orders', 'menu', 'settings'];

/**
 * What every screen gets. `store` is the store document as last heard;
 * `onStore(fn)` calls fn now (if loaded) and on every change, and returns
 * a function that stops it.
 */
const ctx = {
  db, auth, user: null, storeId: null, store: null,
  onStore(fn) {
    storeWatchers.add(fn);
    if (ctx.store) fn(ctx.store);
    return () => storeWatchers.delete(fn);
  },
};
const storeWatchers = new Set();

let stores = [];          // the owner's stores, by name
let screens = [];         // the mounted screens' {stop()}
let stopStoreDoc = null;  // the store document's listener
let loadRun = 0;          // so a slow load for an old account is ignored

function showView(name) {
  for (const v of VIEWS) show($(`view-${v}`), v === name);
  document.body.dataset.view = name;
}

// ---------------------------------------------------------------- signing in

onAuthStateChanged(auth, (user) => {
  closeStore();
  ctx.user = user;
  show($('account'), !!user);
  $('account-email').textContent = user?.email ?? '';
  if (!user) {
    document.title = 'Store owner sign in · QuickServe';
    showView('login');
    return;
  }
  loadStores();
});

const loginForm = $('login-form');
const emailInput = $('login-email');
const passwordInput = $('login-password');

function fieldError(input, message) {
  const error = input.closest('.field').querySelector('.field__error');
  error.textContent = message ?? '';
  show(error, !!message);
  if (message) input.setAttribute('aria-invalid', 'true');
  else input.removeAttribute('aria-invalid');
}

function loginError(message) {
  $('login-error').textContent = message ?? '';
  show($('login-error'), !!message);
}

loginForm.addEventListener('submit', async (e) => {
  e.preventDefault();
  const email = emailInput.value.trim();
  const password = passwordInput.value;
  fieldError(emailInput, email ? null : 'Enter your email');
  fieldError(passwordInput, password ? null : 'Enter your password');
  loginError(null);
  if (!email) { emailInput.focus(); return; }
  if (!password) { passwordInput.focus(); return; }

  const submit = $('login-submit');
  submit.disabled = true;
  submit.querySelector('.btn__label').textContent = 'Signing in…';
  try {
    await signInWithEmailAndPassword(auth, email, password);
    passwordInput.value = '';
  } catch (err) {
    const { message, field } = accountMessage(err?.code, 'logIn');
    if (field === 'email') { fieldError(emailInput, message); emailInput.focus(); }
    else if (field === 'password') { fieldError(passwordInput, message); passwordInput.focus(); }
    else loginError(message);
  } finally {
    submit.disabled = false;
    submit.querySelector('.btn__label').textContent = 'Sign in';
  }
});

for (const input of [emailInput, passwordInput]) {
  input.addEventListener('input', () => { fieldError(input, null); loginError(null); });
}

const leave = () => signOut(auth);
$('sign-out').addEventListener('click', leave);
$('unlinked-out').addEventListener('click', leave);

// ---------------------------------------------------------------- the owner's stores

async function loadStores() {
  const run = ++loadRun;
  const uid = ctx.user.uid;
  document.title = 'QuickServe for stores';
  showView('boot');
  let found;
  try {
    const members = await getDocs(query(collection(db, 'members'), where('uid', '==', uid)));
    const memberDocs = members.docs.map((d) => d.data());
    const ids = [...new Set(memberDocs.map((m) => m.storeId).filter((id) => typeof id === 'string'))];
    const docs = new Map();
    await Promise.all(ids.map(async (id) => {
      const snap = await getDoc(doc(db, 'stores', id));
      if (snap.exists()) docs.set(id, snap.data());
    }));
    found = pickStores(memberDocs, docs);
  } catch (err) {
    if (run !== loadRun) return;
    console.error('Could not load the owner\'s stores', err);
    showView('problem');
    return;
  }
  if (run !== loadRun || ctx.user?.uid !== uid) return;
  stores = found;

  if (stores.length === 0) {
    $('unlinked-text').textContent = NOT_LINKED;
    showView('unlinked');
    return;
  }
  const saved = localStorage.getItem(STORE_KEY);
  const chosen = stores.find((s) => s.id === saved) ?? (stores.length === 1 ? stores[0] : null);
  if (chosen) openStore(chosen.id);
  else showPicker();
}

$('problem-retry').addEventListener('click', () => { if (ctx.user) loadStores(); });
$('unlinked-retry').addEventListener('click', () => { if (ctx.user) loadStores(); });

function showPicker() {
  closeStore();
  document.title = 'Pick a store · QuickServe';
  $('pick-list').replaceChildren(...stores.map((s) => h('li', {},
    h('button', { class: 'pick__store', type: 'button', onclick: () => openStore(s.id) },
      h('span', { class: 'pick__name' }, s.name), icon('chevron-right')))));
  showView('pick');
  $('pick-title').focus();
}

$('switch-store').addEventListener('click', showPicker);

// ---------------------------------------------------------------- one store

function openStore(id) {
  closeStore();
  localStorage.setItem(STORE_KEY, id);
  ctx.storeId = id;
  const known = stores.find((s) => s.id === id);
  $('store-name').textContent = known?.name ?? '';
  show($('switch-store'), stores.length > 1);
  showView('store');
  showTab();

  let first = true;
  stopStoreDoc = onSnapshot(doc(db, 'stores', id), (snap) => {
    if (!snap.exists()) {
      // The store was taken off QuickServe: stop its screens (and any open
      // order), then start again from the owner's list.
      closeStore();
      localStorage.removeItem(STORE_KEY);
      loadStores();
      return;
    }
    ctx.store = snap.data();
    $('store-name').textContent = typeof ctx.store.name === 'string' ? ctx.store.name : '';
    for (const fn of storeWatchers) fn(ctx.store);
    if (first) {
      first = false;
      mountScreens();
    }
  }, (err) => {
    console.error('Store failed to load', err);
    closeStore();
    showView('problem');
  });
}

function mountScreens() {
  // All three run from the start, so the board keeps ringing while the owner
  // is on Menu or Settings.
  screens = [
    mountBoard($('panel-orders'), ctx),
    mountMenu($('panel-menu'), ctx),
    mountSettings($('panel-settings'), ctx),
  ];
}

/** Stops every listener of the open store. */
function closeStore() {
  for (const s of screens) s.stop();
  screens = [];
  stopStoreDoc?.();
  stopStoreDoc = null;
  storeWatchers.clear();
  ctx.storeId = null;
  ctx.store = null;
  for (const t of TABS) $(`panel-${t}`).replaceChildren();
  $('tab-orders-count').textContent = '';
}

// ---------------------------------------------------------------- tabs (#/orders, #/menu, #/settings)

function currentTab() {
  const name = location.hash.replace(/^#\/?/, '').split('/')[0];
  return TABS.includes(name) ? name : 'orders';
}

let shownTab = null;
function showTab() {
  const tab = currentTab();
  // A different tab starts at the top, not where the last one was scrolled to.
  if (shownTab && tab !== shownTab) scrollTo(0, 0);
  shownTab = tab;
  for (const t of TABS) {
    show($(`panel-${t}`), t === tab);
    const link = $(`tab-${t}`);
    if (t === tab) link.setAttribute('aria-current', 'page');
    else link.removeAttribute('aria-current');
  }
}

addEventListener('hashchange', showTab);

// ---------------------------------------------------------------- offline

const offline = () => show($('offline'), !navigator.onLine);
addEventListener('online', offline);
addEventListener('offline', offline);
offline();
