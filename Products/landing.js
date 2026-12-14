// The landing page: the stores, live from the app's database and drawn the way
// the app draws them. Loads only firebase-public.js, never the owner login.
import { firebaseConfig, databaseId } from './firebase-public.js';
import { badge, categoryKinds, categoryLabel, menuOrder, tileColors, validImage } from './lib/stores.js';

const SDK = 'https://www.gstatic.com/firebasejs/11.10.0';
const WAIT_MS = 10000; // after this long without the list, say so instead of showing placeholders
const POPULAR = 5; // the app's Home shows this many in "Popular stores"
const $ = (id) => document.getElementById(id);

/** Builds an element: h('p', { class: 'x' }, 'text', child). */
function h(tag, props = {}, ...children) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) if (v !== null && v !== undefined) el.setAttribute(k, v);
  for (const c of children.flat()) if (c !== null && c !== undefined) el.append(c);
  return el;
}

function icon(name) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  svg.setAttribute('class', 'icon');
  svg.setAttribute('aria-hidden', 'true');
  const use = document.createElementNS('http://www.w3.org/2000/svg', 'use');
  use.setAttribute('href', `#i-${name}`);
  svg.append(use);
  return svg;
}

/** Paints [el] as the app's store tile: the logo on white, or the colour with its badge. */
function paintTile(el, store) {
  const [from, to] = tileColors(store.tile);
  el.style.setProperty('--tile-from', from);
  el.style.setProperty('--tile-to', to);
  if (validImage(store.image)) {
    el.classList.add('tile--logo');
    el.replaceChildren(h('img', { src: store.image, alt: '', decoding: 'async' }));
  } else {
    el.classList.remove('tile--logo');
    el.replaceChildren(h('span', { class: 'tile__badge' }, badge(store.name)));
  }
  return el;
}

/** "Food & Beverages" with a fork and a cup, as on the app's cards. */
function categoryLine(cls, store) {
  const label = categoryLabel(store);
  return label ? h('p', { class: cls }, categoryKinds(label).map(icon), h('span', {}, label)) : null;
}

// ================================================================ drawing the stores

function render(stores) {
  const list = $('store-list');
  list.replaceChildren(...stores.map((s) => h('li', { class: 'store-item' },
    paintTile(h('span', { class: 'tile', 'aria-hidden': 'true' }), s),
    h('p', { class: 'store-item__name' }, String(s.name ?? '')),
    categoryLine('store-item__cat', s))));
  list.removeAttribute('aria-busy');
  list.hidden = stores.length === 0;
  $('stores-count').textContent = stores.length ? `${stores.length} ${stores.length === 1 ? 'store' : 'stores'} so far` : '';
  setStatus(stores.length ? '' : 'The first stores are on their way.', false);
  if (!stores.length) return;

  // The phone: the app's Home row.
  $('phone-stores').replaceChildren(...stores.slice(0, POPULAR).map((s) => h('div', { class: 'app-card' },
    paintTile(h('div', { class: 'tile' }), s),
    h('p', { class: 'app-card__name' }, String(s.name ?? '')),
    categoryLine('app-card__cat', s))));
  // "Pick a store": the first four tiles.
  [...$('step-stores').children].forEach((tile, i) => { if (stores[i]) paintTile(tile, stores[i]); });
}

function setStatus(text, canRetry) {
  $('stores-status-text').textContent = text;
  $('stores-retry').hidden = !canRetry;
  $('stores-status').hidden = !text;
}

// ================================================================ listening

let sdkLoad = null;
let sdkFailed = false;

/** Loads Firebase and this page's instance of it (once). */
function connect() {
  sdkLoad ??= Promise.all([import(`${SDK}/firebase-app.js`), import(`${SDK}/firebase-firestore.js`)])
    .then(([appSdk, fs]) => ({ fs, db: fs.getFirestore(appSdk.initializeApp(firebaseConfig), databaseId) }));
  return sdkLoad;
}

let attempt = 0; // answers from an earlier attempt are ignored
let heard = false; // the list has been drawn at least once
let stop = null;
let timer = 0;

function problem(err) {
  if (err) console.warn('The store list failed:', err);
  if (heard) return; // keep showing the last list
  $('store-list').hidden = true;
  setStatus("The store list couldn't load right now.", true);
}

async function listen() {
  const mine = ++attempt;
  stop?.();
  stop = null;
  clearTimeout(timer);
  if (!heard) {
    $('store-list').hidden = false;
    $('store-list').setAttribute('aria-busy', 'true');
    setStatus('', false);
  }
  timer = setTimeout(() => { if (mine === attempt && !heard) problem(); }, WAIT_MS);

  let firebase;
  try {
    firebase = await connect();
  } catch (err) {
    sdkFailed = true;
    if (mine === attempt) { clearTimeout(timer); problem(err); }
    return;
  }
  if (mine !== attempt) return;
  const { fs, db } = firebase;
  stop = fs.onSnapshot(fs.collection(db, 'stores'), { includeMetadataChanges: true }, (snap) => {
    if (mine !== attempt) return;
    // Offline, Firestore first answers from its (empty) cache: that isn't "no stores".
    if (snap.metadata.fromCache && snap.empty) return;
    heard = true;
    clearTimeout(timer);
    render(snap.docs.map((d) => ({ id: d.id, ...d.data() })).sort(menuOrder));
  }, (err) => {
    if (mine !== attempt) return;
    stop = null;
    problem(err);
  });
}

$('stores-retry').addEventListener('click', () => {
  // A failed download of Firebase itself is remembered by the browser: start the page afresh.
  if (sdkFailed) location.reload();
  else listen();
});

// ================================================================ motion (see the end of landing.css)

/**
 * Parts of the page rise in once as they come into view, 80 ms apart when
 * several arrive together. Only this hides anything, so without scripts (or
 * with reduce motion on) everything is simply there. Parts already on screen,
 * or above it, stay as they are.
 */
function setUpReveals() {
  if (matchMedia('(prefers-reduced-motion: reduce)').matches || !('IntersectionObserver' in window)) return;
  const parts = [...document.querySelectorAll('[data-reveal]')];
  const fold = innerHeight * 0.85;
  for (const el of parts) if (el.getBoundingClientRect().top < fold) el.classList.add('is-in');
  document.documentElement.classList.add('reveals');
  const watcher = new IntersectionObserver((entries) => {
    const arriving = entries.filter((e) => e.isIntersecting).map((e) => e.target)
      .sort((a, b) => (a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : 1));
    arriving.forEach((el, i) => {
      watcher.unobserve(el);
      el.style.setProperty('--reveal-delay', `${i * 80}ms`);
      el.classList.add('is-in');
    });
  }, { rootMargin: '0px 0px -15% 0px' });
  for (const el of parts) if (!el.classList.contains('is-in')) watcher.observe(el);
}

/** The top bar gets its shadow once the page has scrolled 8 px. */
function setUpBar() {
  const bar = document.querySelector('.topbar');
  const marker = document.createElement('div');
  marker.setAttribute('aria-hidden', 'true');
  marker.style.cssText = 'position:absolute;top:0;left:0;width:1px;height:8px;pointer-events:none';
  document.body.prepend(marker);
  new IntersectionObserver(([e]) => bar.classList.toggle('is-stuck', !e.isIntersecting)).observe(marker);
}

setUpReveals();
setUpBar();
listen();
