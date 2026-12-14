import { initializeApp } from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-app.js';
import {
  getAuth, onAuthStateChanged, signInWithEmailAndPassword, signOut,
} from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-auth.js';
import {
  getFirestore, collection, doc, getDoc, getDocs, setDoc, updateDoc, deleteDoc,
  onSnapshot, serverTimestamp, deleteField, Bytes,
} from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-firestore.js';
import { firebaseConfig, databaseId, localLogin, firebaseAccount } from './firebase-config.js';

const app = initializeApp(firebaseConfig);
const auth = getAuth(app);
const db = getFirestore(app, databaseId);

// Tile fills, matching lib/stores/store_data.dart so the preview is what the
// app draws. The key is what gets saved in the store's `tile` field.
const TILES = {
  royal: ['Royal', '#3F74CC', '#1D4FA3'],
  bun: ['Sun', '#EFA45A', '#C9772C'],
  navy: ['Navy', '#1A438C', '#052965'],
  sky: ['Sky', '#6A98E0', '#3966BA'],
  lettuce: ['Lettuce', '#78B04A', '#4E8A2A'],
};

// Addresses firestore.rules keeps for other uses; a store can't take them.
const RESERVED = new Set(['404', '_astro', 'about', 'admin', 'api', 'app', 'brand', 'credits',
  'dashboard', 'download', 'help', 'img', 'login', 'partners', 'privacy', 'quickserve',
  'robots', 's', 'signup', 'sitemap', 'store-loader', 'terms', 'www']);

const $ = (id) => document.getElementById(id);
const show = (el, on) => { el.hidden = !on; };

let stores = [];           // latest snapshot, sorted like the app sorts it
let editingId = null;      // id of the store loaded in the form, or null
let unsubscribeStores = null;

// ---------- pagination ----------

const PAGE_SIZE = 10;
let storePage = 1;
let productPage = 1;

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

const CHEVRON = (dir) => `<svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"><path d="${dir === 'left' ? 'M14.5 6 8.5 12l6 6' : 'M9.5 6l6 6-6 6'}" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>`;

const CARET = `<svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><path d="M6.5 9.5l5.5 5.5 5.5-5.5" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>`;

/** "Go to page": every page number in a small window; picking one calls [onGo]. */
let pageDialog;
function choosePage(pages, page, onGo) {
  if (!pageDialog) {
    pageDialog = document.createElement('dialog');
    pageDialog.className = 'page-dialog';
    pageDialog.setAttribute('aria-label', 'Go to page');
    pageDialog.addEventListener('click', (e) => { if (e.target === pageDialog) pageDialog.close(); });
    document.body.append(pageDialog);
  }
  const title = document.createElement('h2');
  title.textContent = 'Go to page';
  const where = document.createElement('p');
  where.className = 'lead';
  where.textContent = `You are on page ${page} of ${pages}.`;
  const grid = document.createElement('div');
  grid.className = 'page-dialog__grid';
  for (let n = 1; n <= pages; n++) {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'pager__btn' + (n === page ? ' is-current' : '');
    b.textContent = String(n);
    b.setAttribute('aria-label', `Go to page ${n}`);
    if (n === page) b.setAttribute('aria-current', 'page');
    b.addEventListener('click', () => { pageDialog.close(); if (n !== page) onGo(n); });
    grid.append(b);
  }
  const cancel = document.createElement('button');
  cancel.type = 'button';
  cancel.className = 'btn btn--ghost';
  cancel.textContent = 'Cancel';
  cancel.addEventListener('click', () => pageDialog.close());
  const actions = document.createElement('div');
  actions.className = 'actions';
  actions.append(cancel);
  pageDialog.replaceChildren(title, where, grid, actions);
  pageDialog.showModal();
}

/** Fills each of [navs] (one above the list, one below) with the same controls. */
function renderPager(navs, total, page, onGo) {
  for (const nav of [].concat(navs)) buildPager(nav, total, page, onGo);
}

/** Fills [nav] with  ‹ 1 … 4 5 ›  and a "Page 2 of 5" line. Hides it when one page is enough. */
function buildPager(nav, total, page, onGo) {
  const pages = Math.max(1, Math.ceil(total / PAGE_SIZE));
  nav.replaceChildren();
  show(nav, pages > 1);
  if (pages <= 1) return;

  const first = (page - 1) * PAGE_SIZE + 1;
  const last = Math.min(total, page * PAGE_SIZE);
  const status = document.createElement('p');
  status.className = 'pager__status';
  const strong = document.createElement('strong');
  strong.textContent = `Page ${page} of ${pages}`;
  status.append(strong, ` · Showing ${first}–${last} of ${total}`);

  const row = document.createElement('div');
  row.className = 'pager__row';
  const step = (dir, to, disabled) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'pager__btn';
    b.innerHTML = CHEVRON(dir);                   // a fixed picture, no user text
    b.setAttribute('aria-label', dir === 'left' ? 'Previous page' : 'Next page');
    b.disabled = disabled;
    b.addEventListener('click', () => onGo(to));
    return b;
  };
  row.append(step('left', page - 1, page <= 1));
  for (const n of pageNumbers(page, pages)) {
    if (n === '…') {
      const gap = document.createElement('span');
      gap.className = 'pager__gap';
      gap.textContent = '…';
      row.append(gap);
      continue;
    }
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'pager__btn' + (n === page ? ' is-current' : '');
    b.textContent = String(n);
    b.setAttribute('aria-label', `Page ${n}`);
    if (n === page) b.setAttribute('aria-current', 'page');
    b.addEventListener('click', () => onGo(n));
    row.append(b);
  }
  row.append(step('right', page + 1, page >= pages));

  // On a phone the numbered row changes length from page to page and wraps, so
  // the buttons jump about under your thumb. There it is swapped (by CSS) for a
  // fixed stepper: the two arrows never move, the page count sits between them.
  const stepper = document.createElement('div');
  stepper.className = 'pager__stepper';
  const mid = document.createElement('button');   // tap it to pick a page
  mid.type = 'button';
  mid.className = 'pager__mid';
  mid.setAttribute('aria-label', `Page ${page} of ${pages}. Choose a page`);
  mid.addEventListener('click', () => choosePage(pages, page, onGo));
  const midTop = document.createElement('strong');
  midTop.textContent = `Page ${page} of ${pages} `;
  const caret = document.createElement('span');
  caret.className = 'pager__caret';
  caret.innerHTML = CARET;                         // a fixed picture, no user text
  midTop.append(caret);
  const midSub = document.createElement('span');
  midSub.textContent = `Showing ${first}–${last} of ${total}`;
  mid.append(midTop, midSub);
  stepper.append(step('left', page - 1, page <= 1), mid, step('right', page + 1, page >= pages));

  nav.append(row, status, stepper);
}

// ---------- filters ----------

/** Lower-case and without accents, so "ca phe" finds "Cà Phê" and "cafe" finds "Café". */
const plain = (t) => String(t ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '')
  .replace(/đ/g, 'd').replace(/Đ/g, 'D').toLowerCase();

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

const uniq = (list) => [...new Set(list.filter(Boolean))];

const storeFilter = { q: '', cat: '' };
const productFilter = { q: '', section: '', stock: '', sort: 'order' };
const addonFilter = { q: '', group: '' };

const clampPage = (page, total) => Math.min(Math.max(1, page), Math.max(1, Math.ceil(total / PAGE_SIZE)));

// ---------- helpers ----------

/** The store's document id: a lowercase address made from its name. */
function slugify(name) {
  let slug = name.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
    .replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 40).replace(/-+$/, '');
  if (!slug) slug = 'store';
  if (RESERVED.has(slug)) slug += '-store';
  return slug;
}

/** Same rule as Store.badge in the app: a trailing number, else the initial. */
function badge(name) {
  const last = name.trim().split(/\s+/).pop() ?? '';
  if (/^\d+$/.test(last)) return last;
  return name.trim() ? [...name.trim()][0].toUpperCase() : '?';
}

/** Only pictures this page could have made are drawn (a data URL of a web image). */
const IMAGE_OK = /^data:image\/(webp|jpeg|png);base64,[A-Za-z0-9+/=]+$/;
const validImage = (v) => typeof v === 'string' && IMAGE_OK.test(v);

function paintTile(el, tile, name, image) {
  const [, from, to] = TILES[tile] ?? TILES.royal;
  el.style.background = `linear-gradient(135deg, ${from}, ${to})`;
  if (validImage(image)) {
    el.classList.add('has-image');
    // Set inline: the gradient shorthand above would otherwise reset these.
    el.style.backgroundImage = `url("${image}")`;
    el.style.backgroundSize = 'cover';
    el.style.backgroundPosition = 'center';
    el.style.backgroundRepeat = 'no-repeat';
    el.textContent = '';
  } else {
    el.classList.remove('has-image');
    el.textContent = badge(name);
  }
}

function friendly(err) {
  switch (err?.code) {
    case 'auth/invalid-credential':
    case 'auth/wrong-password':
    case 'auth/user-not-found':
    case 'auth/invalid-email':
      return 'That email or password is not right.';
    case 'auth/too-many-requests':
      return 'Too many tries. Wait a minute and try again.';
    case 'auth/network-request-failed':
    case 'unavailable':
      return "Can't reach the internet. Check your connection and try again.";
    case 'permission-denied':
      return "Firebase said no. This account isn't an admin, or the details aren't valid.";
    default:
      return 'Something went wrong. Try again.';
  }
}

function setError(el, message) {
  el.textContent = message ?? '';
  show(el, !!message);
}

let flashTimer;
function flash(message) {
  const el = $('flash');
  el.textContent = message;
  show(el, true);
  clearTimeout(flashTimer);
  flashTimer = setTimeout(() => show(el, false), 3500);
}

function view(name) {
  for (const id of ['loading', 'login', 'not-admin', 'manager']) show($(id), id === name);
}

// ---------- sign in ----------

$('login-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  setError($('login-error'));
  const username = $('login-email').value.trim();
  const password = $('login-password').value;
  if (!username || !password) {
    setError($('login-error'), 'Enter your username and password.');
    return;
  }
  if (username !== localLogin.username || password !== localLogin.password) {
    setError($('login-error'), 'That username or password is not right.');
    return;
  }
  const button = $('login-submit');
  button.disabled = true;
  try {
    // The gate is passed; the page now signs in to Firebase as the admin account.
    await signInWithEmailAndPassword(auth, firebaseAccount.email, firebaseAccount.password);
  } catch (err) {
    setError($('login-error'), friendly(err));
  } finally {
    button.disabled = false;
  }
});

$('sign-out').addEventListener('click', () => signOut(auth));

$('copy-uid').addEventListener('click', async () => {
  try {
    await navigator.clipboard.writeText($('uid').textContent);
    $('copy-uid').textContent = 'Copied';
    setTimeout(() => { $('copy-uid').textContent = 'Copy'; }, 1500);
  } catch { /* the id is selectable by hand */ }
});

$('check-again').addEventListener('click', () => route(auth.currentUser));

async function isAdmin(user) {
  const snap = await getDoc(doc(db, 'admins', user.uid));
  return snap.exists();
}

async function route(user) {
  stopWatching();
  closeProducts();
  closeAddons();
  if (!user) {
    show($('user'), false);
    view('login');
    return;
  }
  view('loading');
  $('user-email').textContent = user.email ?? '';
  show($('user'), true);
  try {
    if (await isAdmin(user)) {
      view('manager');
      startWatching();
      resetForm();
    } else {
      $('uid').textContent = user.uid;
      $('console-link').href =
        `https://console.firebase.google.com/project/${firebaseConfig.projectId}` +
        `/firestore/databases/${databaseId}/data/~2Fadmins`;
      view('not-admin');
    }
  } catch (err) {
    view('not-admin');
    $('uid').textContent = user.uid;
    flash(friendly(err));
  }
}

onAuthStateChanged(auth, route);

// ---------- the list ----------

function stopWatching() {
  unsubscribeStores?.();
  unsubscribeStores = null;
  stores = [];
}

function startWatching() {
  unsubscribeStores = onSnapshot(collection(db, 'stores'), (snap) => {
    setError($('list-error'));
    // Same order the app uses: `order` first, then name.
    stores = snap.docs.map((d) => ({ id: d.id, ...d.data() })).sort((a, b) =>
      (numberOr(a.order) - numberOr(b.order)) || String(a.name ?? '').localeCompare(String(b.name ?? '')));
    renderList();
    if (addonsFor !== null) renderAddons();
    if (editingId === null) $('f-order').placeholder = String(nextOrder());
  }, (err) => setError($('list-error'), friendly(err)));
}

const numberOr = (v) => (typeof v === 'number' ? v : 0);
const CATEGORIES = ['Food', 'Beverages', 'Food and Beverages'];

$('sf-q').addEventListener('input', (e) => { storeFilter.q = e.target.value; storePage = 1; renderList(); });
$('sf-cat').addEventListener('change', (e) => { storeFilter.cat = e.target.value; storePage = 1; renderList(); });
$('sf-clear').addEventListener('click', () => {
  Object.assign(storeFilter, { q: '', cat: '' });
  $('sf-q').value = '';
  storePage = 1;
  renderList();
});

const nextOrder = () => stores.reduce((max, s) => Math.max(max, numberOr(s.order)), 0) + 1;

function renderList() {
  const list = $('stores');
  list.replaceChildren();
  show($('empty'), stores.length === 0);
  show($('store-filters'), stores.length > 0);

  const categories = uniq([...CATEGORIES, ...stores.map((x) => x.category)]);
  storeFilter.cat = fillSelect($('sf-cat'),
    [['', 'All categories'], ...categories.map((c) => [c, c])], storeFilter.cat);
  const narrowed = !!(storeFilter.q.trim() || storeFilter.cat);
  show($('sf-clear'), narrowed);
  const shown = stores.filter((x) =>
    (!storeFilter.cat || x.category === storeFilter.cat)
    && matchesText(`${x.name} ${x.category}`, storeFilter.q));
  $('count').textContent = !stores.length ? '' : narrowed ? `(${shown.length} of ${stores.length})` : `(${stores.length})`;
  show($('stores-nomatch'), stores.length > 0 && shown.length === 0);

  storePage = clampPage(storePage, shown.length);
  renderPager([$('stores-pager-top'), $('stores-pager')], shown.length, storePage, (n) => {
    storePage = n;
    renderList();
    $('list-card').scrollIntoView({ behavior: 'smooth', block: 'start' });
  });

  for (const s of shown.slice((storePage - 1) * PAGE_SIZE, storePage * PAGE_SIZE)) {
    const li = document.createElement('li');
    li.className = 'store' + (s.id === editingId ? ' is-editing' : '');

    const tile = document.createElement('span');
    tile.className = 'tile';
    paintTile(tile, s.tile, String(s.name ?? ''), s.image);

    const text = document.createElement('div');
    text.className = 'store__text';
    const name = document.createElement('div');
    name.className = 'store__name';
    name.textContent = s.name || 'Unnamed store';
    const meta = document.createElement('div');
    meta.className = 'store__meta';
    meta.textContent = [s.category, `#${numberOr(s.order)}`].filter(Boolean).join(' • ');
    text.append(name, meta);

    const actions = document.createElement('div');
    actions.className = 'store__actions';
    actions.append(
      button('Products', 'link', () => openProducts(s)),
      button('Add-ons', 'link', () => openAddons(s)),
      button('Edit', 'link', () => startEdit(s)),
      deleteControl(s),
    );
    li.append(tile, text, actions);
    list.append(li);
  }
}

function button(label, cls, onClick) {
  const b = document.createElement('button');
  b.type = 'button';
  b.className = cls;
  b.textContent = label;
  b.addEventListener('click', onClick);
  return b;
}

/** Delete asks first, in place: "Delete?  Yes  No". */
function deleteControl(s) {
  const holder = document.createElement('span');
  const ask = () => {
    const box = document.createElement('span');
    box.className = 'confirm';
    box.append('Delete?',
      button('Yes', 'link link--danger', async () => {
        try {
          await deleteDoc(doc(db, 'stores', s.id));
          if (editingId === s.id) resetForm();
          flash(`Deleted ${s.name || 'the store'}.`);
        } catch (err) {
          setError($('list-error'), friendly(err));
          rest();
        }
      }),
      button('No', 'link', rest));
    holder.replaceChildren(box);
    box.querySelector('button').focus();
  };
  const rest = () => holder.replaceChildren(button('Delete', 'link link--danger', ask));
  rest();
  return holder;
}

// ---------- a store's products ----------
// Products live in stores/{id}/menu. A product's picture is a separate
// document in stores/{id}/images (bytes), and the product points at it with
// {id, w, h, alt}: the shape firestore.rules allows.

const peso = (n) => '₱' + Number(n).toLocaleString('en-PH');
let productsFor = null;       // the store whose products are open
let productItems = [];        // that store's products
let pictureUrls = new Map();  // image id -> object URL for drawing it

// ---------- a store's add-ons ----------
// Extras offered with its drinks, kept as a list on the store itself.

let addonsFor = null;       // id of the store whose add-ons are open

$('af-q').addEventListener('input', (e) => { addonFilter.q = e.target.value; renderAddons(); });
$('af-group').addEventListener('change', (e) => { addonFilter.group = e.target.value; renderAddons(); });
$('af-clear').addEventListener('click', () => {
  Object.assign(addonFilter, { q: '', group: '' });
  $('af-q').value = '';
  renderAddons();
});

function openAddons(store) {
  addonsFor = store.id;
  Object.assign(addonFilter, { q: '', group: '' });
  $('af-q').value = '';
  showCard('addons');
  renderAddons();
  window.scrollTo({ top: 0 });
}

function closeAddons() {
  addonsFor = null;
  if (productsFor === null) showCard('list');
}
$('addons-back').addEventListener('click', closeAddons);

const addonsOf = (store) => (Array.isArray(store?.addons) ? store.addons : []);

function renderAddons() {
  const store = stores.find((x) => x.id === addonsFor);
  if (!store) { closeAddons(); return; }               // it was deleted meanwhile
  $('addons-store').textContent = store.name || 'Unnamed store';
  const addons = addonsOf(store);
  show($('addons-empty'), addons.length === 0);
  show($('addon-filters'), addons.length > 0);

  addonFilter.group = fillSelect($('af-group'),
    [['', 'All groups'], ...uniq(addons.map((a) => a.group || 'Other')).map((g) => [g, g])], addonFilter.group);
  const narrowed = !!(addonFilter.q.trim() || addonFilter.group);
  show($('af-clear'), narrowed);

  const body = $('addons-body');
  body.replaceChildren();
  // Grouped, in the order each group first appears; `index` is the place in the saved list.
  const groups = new Map();
  let shown = 0;
  addons.forEach((a, index) => {
    const key = a.group || 'Other';
    if (addonFilter.group && key !== addonFilter.group) return;
    if (!matchesText(`${a.name} ${key}`, addonFilter.q)) return;
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push({ ...a, index });
    shown++;
  });
  $('addons-count').textContent = !addons.length ? '' : narrowed ? `(${shown} of ${addons.length})` : `(${addons.length})`;
  show($('addons-nomatch'), addons.length > 0 && shown === 0);
  for (const [group, list] of groups) {
    body.append(el('h3', 'menu-section', group));
    const ul = el('ul', 'addon-rows');
    for (const a of list) {
      const li = el('li', 'addon-row');
      li.append(el('span', 'addon-row__name', a.name), el('span', 'addon-row__price', peso(a.price)));
      const actions = el('span', 'addon-row__actions');
      actions.append(
        button('Edit', 'link', () => openAddonForm(a.index)),
        addonDelete(a.index, a.name),
      );
      li.append(actions);
      ul.append(li);
    }
    body.append(ul);
  }
}

/** Saves the store's whole add-on list (they are one list on the store). */
async function saveAddons(next) {
  await updateDoc(doc(db, 'stores', addonsFor), { addons: next });
}

function addonDelete(index, name) {
  const holder = document.createElement('span');
  const rest = () => holder.replaceChildren(button('Delete', 'link link--danger', ask));
  const ask = () => {
    const box = el('span', 'confirm');
    box.append('Delete?',
      button('Yes', 'link link--danger', async () => {
        setError($('addons-error'));
        try {
          const current = addonsOf(stores.find((x) => x.id === addonsFor));
          await saveAddons(current.filter((_, i) => i !== index));
          flash(`Deleted ${name}.`);
        } catch (err) {
          setError($('addons-error'), friendly(err));
          rest();
        }
      }),
      button('No', 'link', rest));
    holder.replaceChildren(box);
    box.querySelector('button').focus();
  };
  rest();
  return holder;
}

// ---- the add-on form (a dialog) ----

const adialog = $('addon-dialog');
let editingAddon = null;     // index being edited, or null for a new one

$('add-addon').addEventListener('click', () => openAddonForm(null));
$('addon-cancel').addEventListener('click', () => adialog.close());
adialog.addEventListener('click', (e) => { if (e.target === adialog) adialog.close(); });
$('addon-form').addEventListener('input', (e) => {
  e.target.removeAttribute?.('aria-invalid');
  setError($('addon-error'));
});

function openAddonForm(index) {
  const store = stores.find((x) => x.id === addonsFor);
  const current = addonsOf(store);
  editingAddon = index;
  const item = index === null ? null : current[index];
  $('addon-form').reset();
  setError($('addon-error'));
  for (const input of $('addon-form').querySelectorAll('input')) input.removeAttribute('aria-invalid');
  $('addon-title').textContent = item ? 'Edit add-on' : 'Add an add-on';
  $('addon-save').textContent = item ? 'Save changes' : 'Add add-on';
  $('a-groups').replaceChildren(...[...new Set(current.map((a) => a.group).filter(Boolean))].map((g) => new Option(g)));
  $('a-name').value = item?.name ?? '';
  $('a-group').value = item?.group ?? '';
  $('a-price').value = item ? numberOr(item.price) : '';
  adialog.showModal();
  $('a-name').focus();
}

function aInvalid(inputId, message) {
  $(inputId).setAttribute('aria-invalid', 'true');
  $(inputId).focus();
  setError($('addon-error'), message);
}

$('addon-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  setError($('addon-error'));
  const name = $('a-name').value.trim();
  const group = $('a-group').value.trim();
  const priceText = $('a-price').value.trim();
  const price = Number(priceText);
  const current = addonsOf(stores.find((x) => x.id === addonsFor));

  if (!name) return aInvalid('a-name', 'Give the add-on a name.');
  if (!group) return aInvalid('a-group', 'Choose or type a group, like Toppings.');
  if (priceText === '' || !Number.isInteger(price) || price < 0 || price > 100000) {
    return aInvalid('a-price', 'Enter the price in pesos, like 15.');
  }
  const same = (a) => (a.name || '').toLowerCase() === name.toLowerCase() && (a.group || '').toLowerCase() === group.toLowerCase();
  if (current.some((a, i) => i !== editingAddon && same(a))) {
    return aInvalid('a-name', `${group} already has an add-on called ${name}.`);
  }

  const entry = { group, name, price };
  const next = editingAddon === null
    ? [...current, entry]
    : current.map((a, i) => (i === editingAddon ? entry : a));
  const submit = $('addon-save');
  submit.disabled = true;
  try {
    await saveAddons(next);
    adialog.close();
    flash(editingAddon === null ? `Added ${name}.` : `Saved ${name}.`);
  } catch (err) {
    setError($('addon-error'), friendly(err));
  } finally {
    submit.disabled = false;
  }
});

/** Shows one of the right-hand screens: the stores, a store's products, or its add-ons. */
function showCard(name) {
  $('manager').classList.toggle('is-detail', name !== 'list');
  show($('list-card'), name === 'list');
  show($('products-card'), name === 'products');
  show($('addons-card'), name === 'addons');
}

function closeProducts() {
  productsFor = null;
  for (const url of pictureUrls.values()) URL.revokeObjectURL(url);
  pictureUrls = new Map();
  if (addonsFor === null) showCard('list');
}
$('products-back').addEventListener('click', closeProducts);

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

async function openProducts(store) {
  productsFor = store;
  productPage = 1;
  Object.assign(productFilter, { q: '', section: '', stock: '', sort: 'order' });
  $('pf-q').value = '';
  showCard('products');
  $('products-store').textContent = store.name || 'Unnamed store';
  $('products-count').textContent = '';
  $('products-body').replaceChildren(el('p', 'loading', 'Loading products…'));
  setError($('products-error'));
  show($('products-empty'), false);
  window.scrollTo({ top: 0 });
  await loadProducts();
}

$('pf-q').addEventListener('input', (e) => { productFilter.q = e.target.value; productPage = 1; renderProducts(); });
for (const [id, key] of [['pf-section', 'section'], ['pf-stock', 'stock'], ['pf-sort', 'sort']]) {
  $(id).addEventListener('change', (e) => { productFilter[key] = e.target.value; productPage = 1; renderProducts(); });
}
$('pf-clear').addEventListener('click', () => {
  Object.assign(productFilter, { q: '', section: '', stock: '', sort: 'order' });
  $('pf-q').value = '';
  productPage = 1;
  renderProducts();
});

async function loadProducts() {
  const store = productsFor;
  if (!store) return;
  try {
    const [menu, images] = await Promise.all([
      getDocs(collection(db, 'stores', store.id, 'menu')),
      getDocs(collection(db, 'stores', store.id, 'images')),
    ]);
    if (productsFor?.id !== store.id) return;     // they went back, or opened another
    for (const url of pictureUrls.values()) URL.revokeObjectURL(url);
    pictureUrls = new Map(images.docs.map((d) => {
      const { data, type } = d.data();
      return [d.id, URL.createObjectURL(new Blob([data.toUint8Array()], { type }))];
    }));
    productItems = menu.docs.map((d) => ({ id: d.id, ...d.data() }));
    renderProducts();
  } catch (err) {
    if (productsFor?.id !== store.id) return;
    $('products-body').replaceChildren();
    setError($('products-error'), friendly(err));
  }
}

const SORTS = [
  ['order', 'Menu order'],
  ['name', 'Name A–Z'],
  ['price-asc', 'Price: low to high'],
  ['price-desc', 'Price: high to low'],
];
const lowestPrice = (item) => numberOr(item.price);

function renderProducts() {
  const all = [...productItems].sort((a, b) =>
    numberOr(a.order) - numberOr(b.order) || String(a.name).localeCompare(String(b.name)));
  const body = $('products-body');
  body.replaceChildren();
  show($('products-empty'), all.length === 0);
  show($('product-filters'), all.length > 0);

  // The dropdowns offer what the store actually has.
  productFilter.section = fillSelect($('pf-section'),
    [['', 'All sections'], ...uniq(all.map((p) => p.section)).map((x) => [x, x])], productFilter.section);
  productFilter.stock = fillSelect($('pf-stock'),
    [['', 'All stock'], ['available', 'Available'], ['soldout', 'Sold out']], productFilter.stock);
  productFilter.sort = fillSelect($('pf-sort'), SORTS, productFilter.sort);

  const narrowed = !!(productFilter.q.trim() || productFilter.section || productFilter.stock);
  show($('pf-clear'), narrowed || productFilter.sort !== 'order');
  const items = all.filter((p) =>
    (!productFilter.section || p.section === productFilter.section)
    && (!productFilter.stock || (productFilter.stock === 'soldout') === (p.available === false))
    && matchesText(`${p.name} ${p.section} ${(p.tags ?? []).join(' ')} ${p.description ?? ''}`, productFilter.q));
  if (productFilter.sort === 'name') items.sort((a, b) => String(a.name).localeCompare(String(b.name)));
  if (productFilter.sort === 'price-asc') items.sort((a, b) => lowestPrice(a) - lowestPrice(b) || String(a.name).localeCompare(String(b.name)));
  if (productFilter.sort === 'price-desc') items.sort((a, b) => lowestPrice(b) - lowestPrice(a) || String(a.name).localeCompare(String(b.name)));

  $('products-count').textContent = !all.length ? '' : narrowed ? `(${items.length} of ${all.length})` : `(${all.length})`;
  show($('products-nomatch'), all.length > 0 && items.length === 0);

  productPage = clampPage(productPage, items.length);
  renderPager([$('products-pager-top'), $('products-pager')], items.length, productPage, (n) => {
    productPage = n;
    renderProducts();
    $('products-card').scrollIntoView({ behavior: 'smooth', block: 'start' });
  });

  const onPage = items.slice((productPage - 1) * PAGE_SIZE, productPage * PAGE_SIZE);
  if (productFilter.sort !== 'order') {
    // A sorted list stays one list; each row says which section it belongs to.
    const ul = el('ul', 'products');
    for (const item of onPage) ul.append(productRow(item, true));
    body.append(ul);
    return;
  }

  // In menu order: sections, in the order their first product appears on this page.
  const sections = new Map();
  for (const item of onPage) {
    const key = item.section || 'Other';
    if (!sections.has(key)) sections.set(key, []);
    sections.get(key).push(item);
  }
  for (const [name, list] of sections) {
    body.append(el('h3', 'menu-section', name));
    const ul = el('ul', 'products');
    for (const item of list) ul.append(productRow(item));
    body.append(ul);
  }
}

const sizeOptions = (item) => {
  const group = Array.isArray(item.optionGroups) ? item.optionGroups.find((g) => g?.name === 'Size') : null;
  return Array.isArray(group?.options) && group.options.length ? group.options : null;
};

function productRow(item, withSection = false) {
  const li = el('li', 'product' + (item.available === false ? ' is-soldout' : ''));
  const pic = el('span', 'product__pic');
  const url = pictureUrls.get(item.image?.id);
  if (url) pic.style.backgroundImage = `url("${url}")`;
  pic.setAttribute('role', 'img');
  pic.setAttribute('aria-label', item.name || 'Product');

  const text = el('div', 'product__text');
  text.append(el('div', 'product__name', item.name || 'Unnamed product'));
  const meta = [withSection ? item.section : null, ...(Array.isArray(item.tags) ? item.tags : []), item.description]
    .filter(Boolean).join(' · ');
  if (meta) text.append(el('div', 'product__meta', meta));
  if (item.available === false) text.append(el('div', 'product__flag', 'Sold out'));

  const prices = el('div', 'product__prices');
  const sizes = sizeOptions(item);
  if (sizes) {
    for (const o of sizes) {
      const line = el('div', 'size-line');
      line.append(el('small', '', o.name), el('span', '', peso(o.price)));
      prices.append(line);
    }
  } else {
    prices.append(el('div', '', peso(item.price)));
  }

  const actions = el('div', 'product__actions');
  actions.append(
    button(item.available === false ? 'Back in stock' : 'Sold out', 'link', () => toggleAvailable(item)),
    button('Edit', 'link', () => openProductForm(item)),
    productDelete(item),
  );
  li.append(pic, text, prices, actions);
  return li;
}

async function toggleAvailable(item) {
  setError($('products-error'));
  try {
    await updateDoc(doc(db, 'stores', productsFor.id, 'menu', item.id),
      { available: item.available === false, updatedAt: serverTimestamp() });
    await loadProducts();
  } catch (err) {
    setError($('products-error'), friendly(err));
  }
}

function productDelete(item) {
  const holder = document.createElement('span');
  const rest = () => holder.replaceChildren(button('Delete', 'link link--danger', ask));
  const ask = () => {
    const box = el('span', 'confirm');
    box.append('Delete?',
      button('Yes', 'link link--danger', async () => {
        try {
          const sid = productsFor.id;
          await deleteDoc(doc(db, 'stores', sid, 'menu', item.id));
          if (item.image?.id) await deleteDoc(doc(db, 'stores', sid, 'images', item.image.id)).catch(() => {});
          flash(`Deleted ${item.name}.`);
          await loadProducts();
        } catch (err) {
          setError($('products-error'), friendly(err));
          rest();
        }
      }),
      button('No', 'link', rest));
    holder.replaceChildren(box);
    box.querySelector('button').focus();
  };
  rest();
  return holder;
}

// ---- the product form (a dialog) ----

const pform = $('product-form');
const pdialog = $('product-dialog');
let editingItem = null;      // the product being edited, or null for a new one
let pPicture = null;         // a picture picked just now: {bytes, type, w, h, url}
let pPictureCleared = false; // the current picture was removed

// A message about a field goes away as soon as that field is touched.
pform.addEventListener('input', (e) => {
  e.target.removeAttribute?.('aria-invalid');
  setError($('product-error'));
});

$('add-product').addEventListener('click', () => openProductForm(null));
$('product-cancel').addEventListener('click', () => pdialog.close());
pdialog.addEventListener('click', (e) => { if (e.target === pdialog) pdialog.close(); });   // click on the backdrop

$('p-sizes').addEventListener('change', syncSizeFields);
function syncSizeFields() {
  const sizes = $('p-sizes').checked;
  show($('p-single'), !sizes);
  show($('p-pair'), sizes);
}

function paintProductPicture() {
  const box = $('p-preview');
  const url = pPicture?.url ?? (!pPictureCleared ? pictureUrls.get(editingItem?.image?.id) : null);
  box.style.backgroundImage = url ? `url("${url}")` : '';
  box.classList.toggle('is-empty', !url);
  show($('p-image-remove'), !!url);
}

function openProductForm(item) {
  editingItem = item;
  pPicture = null;
  pPictureCleared = false;
  pform.reset();
  setError($('product-error'));
  for (const input of pform.querySelectorAll('input')) input.removeAttribute('aria-invalid');
  $('product-title').textContent = item ? 'Edit product' : 'Add a product';
  $('product-save').textContent = item ? 'Save changes' : 'Add product';

  // Section suggestions: the store's own sections.
  $('p-sections').replaceChildren(...[...new Set(productItems.map((p) => p.section).filter(Boolean))]
    .map((s) => new Option(s)));

  const sizes = item ? sizeOptions(item) : null;
  $('p-name').value = item?.name ?? '';
  $('p-section').value = item?.section ?? '';
  $('p-sub').value = Array.isArray(item?.tags) ? item.tags[0] ?? '' : '';
  $('p-description').value = item?.description ?? '';
  $('p-sizes').checked = !!sizes;
  $('p-price').value = !sizes && item ? item.price : '';
  $('p-medium').value = sizes?.find((o) => o.name === 'Medium')?.price ?? '';
  $('p-large').value = sizes?.find((o) => o.name === 'Large')?.price ?? '';
  $('p-available').checked = item ? item.available !== false : true;
  $('p-order').value = item ? numberOr(item.order) : '';
  $('p-order').placeholder = String(productItems.reduce((m, p) => Math.max(m, numberOr(p.order)), -1) + 1);
  $('p-image').value = '';
  $('p-image-note').textContent = '';
  syncSizeFields();
  paintProductPicture();
  pdialog.showModal();
  $('p-name').focus();
}

$('p-image').addEventListener('change', async (e) => {
  const file = e.target.files[0];
  if (!file) return;
  const note = $('p-image-note');
  note.classList.remove('is-error');
  if (!file.type.startsWith('image/')) {
    note.textContent = 'That file is not a picture.';
    note.classList.add('is-error');
    e.target.value = '';
    return;
  }
  note.textContent = 'Preparing picture…';
  try {
    const { url, w, h } = await shrink(file);
    const type = url.slice(5, url.indexOf(';'));
    const bytes = Uint8Array.from(atob(url.slice(url.indexOf(',') + 1)), (c) => c.charCodeAt(0));
    if (pPicture?.url) URL.revokeObjectURL(pPicture.url);
    pPicture = { bytes, type, w, h, url: URL.createObjectURL(new Blob([bytes], { type })) };
    pPictureCleared = false;
    note.textContent = `Picture ready (${Math.max(1, Math.round(bytes.length / 1024))} KB).`;
    paintProductPicture();
  } catch {
    note.textContent = "Couldn't use that picture. Try another one.";
    note.classList.add('is-error');
    e.target.value = '';
  }
});

$('p-image-remove').addEventListener('click', () => {
  if (pPicture?.url) URL.revokeObjectURL(pPicture.url);
  pPicture = null;
  pPictureCleared = true;
  $('p-image').value = '';
  $('p-image-note').textContent = '';
  paintProductPicture();
});

function pInvalid(inputId, message) {
  $(inputId).setAttribute('aria-invalid', 'true');
  $(inputId).focus();
  setError($('product-error'), message);
}

/** A whole-peso amount from a field, or null if it isn't one. */
const pesos = (id) => {
  const text = $(id).value.trim();
  const n = Number(text);
  return text !== '' && Number.isInteger(n) && n >= 0 && n <= 100000 ? n : null;
};

pform.addEventListener('submit', async (e) => {
  e.preventDefault();
  setError($('product-error'));
  for (const input of pform.querySelectorAll('input')) input.removeAttribute('aria-invalid');

  const name = $('p-name').value.trim();
  const section = $('p-section').value.trim();
  const sub = $('p-sub').value.trim();
  const description = $('p-description').value.trim();
  const sizes = $('p-sizes').checked;
  const orderText = $('p-order').value.trim();
  const order = orderText === '' ? Number($('p-order').placeholder) : Number(orderText);

  if (!name) return pInvalid('p-name', 'Give the product a name.');
  if (!section) return pInvalid('p-section', 'Choose or type a section, like Premium.');
  let price, optionGroups = (Array.isArray(editingItem?.optionGroups) ? editingItem.optionGroups : [])
    .filter((g) => g?.name !== 'Size');
  if (sizes) {
    const medium = pesos('p-medium'), large = pesos('p-large');
    if (medium === null) return pInvalid('p-medium', 'Enter the Medium price in pesos.');
    if (large === null) return pInvalid('p-large', 'Enter the Large price in pesos.');
    price = Math.min(medium, large);
    optionGroups.push({ name: 'Size', min: 1, max: 1,
      options: [{ name: 'Medium', price: medium }, { name: 'Large', price: large }] });
  } else {
    price = pesos('p-price');
    if (price === null) return pInvalid('p-price', 'Enter the price in pesos, like 65.');
  }
  if (!Number.isInteger(order) || order < 0) return pInvalid('p-order', 'Position must be a whole number.');

  const sid = productsFor.id;
  const itemId = editingItem?.id ?? doc(collection(db, 'stores', sid, 'menu')).id;
  const data = { name, price, section, order, available: $('p-available').checked, updatedAt: serverTimestamp() };
  if (description) data.description = description;
  if (sub) data.tags = [sub];
  if (optionGroups.length) data.optionGroups = optionGroups;

  const submit = $('product-save');
  submit.disabled = true;
  let newImageId = null;
  try {
    if (pPicture) {
      newImageId = doc(collection(db, 'stores', sid, 'images')).id;
      await setDoc(doc(db, 'stores', sid, 'images', newImageId), {
        data: Bytes.fromUint8Array(pPicture.bytes), type: pPicture.type, w: pPicture.w, h: pPicture.h,
        alt: name.slice(0, 160), createdAt: serverTimestamp(),
      });
      data.image = { id: newImageId, w: pPicture.w, h: pPicture.h, alt: name.slice(0, 160) };
    } else if (editingItem?.image && !pPictureCleared) {
      data.image = { ...editingItem.image, alt: name.slice(0, 160) };
    }
    await setDoc(doc(db, 'stores', sid, 'menu', itemId), data);
    // The old picture is no longer used.
    const oldId = editingItem?.image?.id;
    if (oldId && oldId !== data.image?.id) await deleteDoc(doc(db, 'stores', sid, 'images', oldId)).catch(() => {});
    pdialog.close();
    flash(editingItem ? `Saved ${name}.` : `Added ${name}.`);
    await loadProducts();
  } catch (err) {
    if (newImageId) await deleteDoc(doc(db, 'stores', sid, 'images', newImageId)).catch(() => {});
    setError($('product-error'), friendly(err));
  } finally {
    submit.disabled = false;
  }
});

// ---------- the form ----------

const form = $('store-form');
const swatches = $('swatches');

for (const [key, [label]] of Object.entries(TILES)) {
  const wrap = document.createElement('label');
  wrap.className = 'swatch';
  const radio = document.createElement('input');
  radio.type = 'radio';
  radio.name = 'tile';
  radio.value = key;
  radio.setAttribute('aria-label', label);
  const tile = document.createElement('span');
  tile.className = 'tile';
  tile.dataset.label = label;
  const [, from, to] = TILES[key];
  tile.style.background = `linear-gradient(135deg, ${from}, ${to})`;
  wrap.append(radio, tile);
  swatches.append(wrap);
}

// ---- the picture ----
// Stored right in the store document as a data URL ("data:image/webp;base64,…"),
// so no file storage is needed. It is shrunk first: a store document may not
// pass 1 MiB, and the app downloads every store at once.
let imageData = null;       // data URL to show/save, or null for none
let imageChanged = false;   // true once the picture was picked or removed

const MAX_SIDE = 480;       // pixels, longest side
const MAX_CHARS = 140_000;  // about 100 KB of picture

async function shrink(file) {
  const bitmap = await createImageBitmap(file, { imageOrientation: 'from-image' });
  let scale = Math.min(1, MAX_SIDE / Math.max(bitmap.width, bitmap.height));
  for (let pass = 0; pass < 5; pass++) {
    const w = Math.max(1, Math.round(bitmap.width * scale));
    const h = Math.max(1, Math.round(bitmap.height * scale));
    const canvas = document.createElement('canvas');
    canvas.width = w;
    canvas.height = h;
    const ctx = canvas.getContext('2d');
    ctx.drawImage(bitmap, 0, 0, w, h);
    for (const quality of [0.85, 0.7, 0.55, 0.4]) {
      let url = canvas.toDataURL('image/webp', quality);
      if (!url.startsWith('data:image/webp')) {
        // A browser without WebP: JPEG has no see-through, so paint white behind.
        const flat = document.createElement('canvas');
        flat.width = w;
        flat.height = h;
        const fctx = flat.getContext('2d');
        fctx.fillStyle = '#fff';
        fctx.fillRect(0, 0, w, h);
        fctx.drawImage(canvas, 0, 0);
        url = flat.toDataURL('image/jpeg', quality);
      }
      if (url.length <= MAX_CHARS) { bitmap.close(); return { url, w, h }; }
    }
    scale *= 0.75;
  }
  bitmap.close();
  throw new Error('too-big');
}

function setImage(data, changed) {
  imageData = data;
  imageChanged = changed;
  const note = $('image-note');
  note.parentElement.classList.remove('is-error');
  note.textContent = data
    ? `Picture ready (${Math.max(1, Math.round(data.length * 0.75 / 1024))} KB).`
    : 'No picture. The tile colour is used.';
  show($('image-remove'), !!data);
  updatePreview();
}

$('f-image').addEventListener('change', async (e) => {
  const file = e.target.files[0];
  if (!file) return;
  const note = $('image-note');
  if (!file.type.startsWith('image/')) {
    note.textContent = 'That file is not a picture.';
    note.parentElement.classList.add('is-error');
    e.target.value = '';
    return;
  }
  note.parentElement.classList.remove('is-error');
  note.textContent = 'Preparing picture…';
  try {
    setImage((await shrink(file)).url, true);
  } catch {
    note.textContent = "Couldn't use that picture. Try another one.";
    note.parentElement.classList.add('is-error');
    e.target.value = '';
  }
});

$('image-remove').addEventListener('click', () => {
  $('f-image').value = '';
  setImage(null, true);
});

const chosenTile = () => form.elements.tile.value || 'royal';

function updatePreview() {
  const name = $('f-name').value;
  paintTile($('preview-tile'), chosenTile(), name, imageData);
  $('preview-name').textContent = name.trim() || 'Store name';
  $('preview-cat').textContent = pickedCategories().join(' and ');
}
form.addEventListener('input', (e) => {
  if (e.target.id !== 'f-image') {
    e.target.removeAttribute?.('aria-invalid');
    setError($('form-error'));
  }
  updatePreview();
});

// ---------- categories ----------
// A store is Food, Beverages or both. With both, the app shows one card per
// category, and each menu section / add-on group says which card it is on.

const catBoxes = () => [$('f-cat-food'), $('f-cat-bev')];
const pickedCategories = () => catBoxes().filter((b) => b.checked).map((b) => b.value);

/** The categories a saved store has: the list if it has one, else what its
 *  old free-text category says. */
function categoriesOf(s) {
  if (Array.isArray(s.categories) && s.categories.length) return s.categories.filter((c) => typeof c === 'string');
  const text = String(s.category ?? '').toLowerCase();
  return [text.includes('food') ? 'Food' : null, text.includes('bever') ? 'Beverages' : null].filter(Boolean);
}

let mapNames = null;        // section and group names of the store being edited; null while loading
let mapChoices = {};        // name -> 'Food' | 'Beverages' | '' (both)

function renderCatMap() {
  const both = pickedCategories().length === 2;
  show($('cat-map'), both);
  if (!both) return;
  const rows = $('cat-map-rows');
  rows.replaceChildren();
  if (mapNames === null) {
    $('cat-map-note').textContent = 'Loading the menu…';
    return;
  }
  for (const name of mapNames) {
    const row = el('label', 'catmap__row');
    const select = document.createElement('select');
    select.dataset.name = name;
    select.add(new Option('Food', 'Food'));
    select.add(new Option('Beverages', 'Beverages'));
    select.add(new Option('Both cards', ''));
    select.value = mapChoices[name] ?? '';
    select.addEventListener('change', () => { mapChoices[name] = select.value; });
    row.append(el('span', '', name), select);
    rows.append(row);
  }
  $('cat-map-note').textContent = mapNames.length
    ? 'A part set to "Both cards" shows on both.'
    : 'No menu sections yet. Add products, then edit this store to sort them.';
}
for (const box of catBoxes()) box.addEventListener('change', renderCatMap);

/** Reads the menu sections and add-on groups of a store for the list above. */
async function loadMapNames(store) {
  mapNames = null;
  mapChoices = { ...(store.sectionCategories ?? {}) };
  renderCatMap();
  try {
    const menu = await getDocs(collection(db, 'stores', store.id, 'menu'));
    if (editingId !== store.id) return;           // they moved on
    const names = menu.docs.map((d) => d.data().section);
    for (const a of Array.isArray(store.addons) ? store.addons : []) names.push(a?.group);
    mapNames = uniq(names.map((n) => (typeof n === 'string' ? n.trim() : '')));
  } catch {
    if (editingId !== store.id) return;
    mapNames = Object.keys(mapChoices);
  }
  renderCatMap();
}

function resetForm() {
  editingId = null;
  form.reset();
  mapNames = [];
  mapChoices = {};
  renderCatMap();
  form.elements.tile.value = 'royal';
  setImage(null, false);
  $('f-order').placeholder = String(nextOrder());
  countNote();
  $('form-title').textContent = 'Add a Store';
  $('form-submit').textContent = 'Add Store';
  show($('form-cancel'), false);
  setError($('form-error'));
  for (const input of form.querySelectorAll('input, select, textarea')) input.removeAttribute('aria-invalid');
  updatePreview();
  renderList();
}

function startEdit(s) {
  editingId = s.id;
  $('f-name').value = s.name ?? '';
  const cats = categoriesOf(s);
  $('f-cat-food').checked = cats.includes('Food');
  $('f-cat-bev').checked = cats.includes('Beverages');
  loadMapNames(s);
  form.elements.tile.value = TILES[s.tile] ? s.tile : 'royal';
  $('f-order').value = numberOr(s.order) || '';
  $('f-note').value = typeof s.pickupNote === 'string' ? s.pickupNote : '';
  countNote();
  $('f-image').value = '';
  setImage(validImage(s.image) ? s.image : null, false);
  $('form-title').textContent = 'Edit Store';
  $('form-submit').textContent = 'Save changes';
  show($('form-cancel'), true);
  setError($('form-error'));
  updatePreview();
  renderList();
  $('f-name').focus();
  form.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
}

$('form-cancel').addEventListener('click', resetForm);

/** Keeps the "n / 200" under the terms box up to date. */
function countNote() {
  $('f-note-count').textContent = `${$('f-note').value.length} / 200`;
}
$('f-note').addEventListener('input', countNote);

form.addEventListener('submit', async (e) => {
  e.preventDefault();
  setError($('form-error'));
  for (const input of form.querySelectorAll('input, select')) input.removeAttribute('aria-invalid');

  const name = $('f-name').value.trim();
  const categories = pickedCategories();
  const category = categories.join(' and ');
  const orderText = $('f-order').value.trim();
  const order = orderText === '' ? nextOrder() : Number(orderText);

  if (!name) return invalid('f-name', 'Give the store a name.');
  if (!categories.length) return invalid('f-cat-food', 'Tick Food, Beverages or both.');
  if (!Number.isInteger(order) || order < 1) {
    return invalid('f-order', 'Position must be a whole number, 1 or higher.');
  }

  const data = { name, category, categories, tile: chosenTile(), order };
  // Terms shown on the store page ("Before you order"); empty removes them.
  const note = $('f-note').value.trim().replace(/\s+/g, ' ');
  if (note) data.pickupNote = note;
  else if (editingId) data.pickupNote = deleteField();
  // Which card each menu section / add-on group is on (only with both).
  // Start from what is saved, so a menu that hasn't finished loading can't
  // wipe it.
  const saved = editingId ? stores.find((x) => x.id === editingId) : null;
  if (categories.length === 2) {
    const sorted = { ...(saved?.sectionCategories ?? {}), ...mapChoices };
    for (const name of Object.keys(sorted)) if (!sorted[name]) delete sorted[name];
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
  const submit = $('form-submit');
  submit.disabled = true;
  try {
    if (editingId) {
      await updateDoc(doc(db, 'stores', editingId), data);
      flash(`Saved ${name}.`);
    } else {
      const id = await freeId(slugify(name));
      await setDoc(doc(db, 'stores', id), { ...data, createdAt: serverTimestamp() });
      flash(`Added ${name}. It is in the app now.`);
    }
    resetForm();
  } catch (err) {
    setError($('form-error'), friendly(err));
  } finally {
    submit.disabled = false;
  }
});

function invalid(inputId, message) {
  $(inputId).setAttribute('aria-invalid', 'true');
  $(inputId).focus();
  setError($('form-error'), message);
}

/** The first address from `base`, `base-2`, `base-3`… that no store has. */
async function freeId(base) {
  for (let n = 1; n < 100; n++) {
    const id = n === 1 ? base : `${base.slice(0, 37).replace(/-+$/, '')}-${n}`;
    if (!(await getDoc(doc(db, 'stores', id))).exists()) return id;
  }
  throw new Error('no free id');
}
