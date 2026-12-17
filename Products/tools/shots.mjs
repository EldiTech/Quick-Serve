// Screenshots of the website, for checking a change to its look by eye. Dev only
// (hosting leaves tools/ out). Run in Products/:
//
//   node tools/shots.mjs [--reduce] [--only <name>]
//
// It starts tools/serve.mjs on port 5198, opens a headless Edge or Chrome (or
// the browser in the BROWSER environment variable) with a fresh profile, drives
// it over the DevTools protocol with Node's own WebSocket (no packages), and
// writes ../build/web-shots/<name>.png for each scene below. --reduce asks the
// pages for less motion and adds "-reduce" to the names.
//
// The board and menu scenes can't sign in, so they draw the same elements and
// classes js/store/board.js and js/store/menu.js draw, with made-up orders.

import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const site = fileURLToPath(new URL('..', import.meta.url));
const out = resolve(site, '../build/web-shots');
const PORT = 5198;
const DEBUG_PORT = 9333;
const SETTLE_MS = 1200;

const args = process.argv.slice(2);
const reduce = args.includes('--reduce');
const only = args.includes('--only') ? args[args.indexOf('--only') + 1] : null;

const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

// ---------------------------------------------------------------- scenes

/** A page-side wait: true once `condition` holds, false after `ms`. */
const waitFor = (condition, ms) => `(async () => {
  const end = Date.now() + ${ms};
  while (Date.now() < end) {
    if (${condition}) return true;
    await new Promise((done) => setTimeout(done, 100));
  }
  return ${condition};
})()`;

/** Scrolls to the bottom 400 px at a time and back, so what rises in on scroll shows. */
async function revealAll(page) {
  await page.evaluate(`(async () => {
    const step = (y) => new Promise((done) => { scrollTo({ top: y, behavior: 'instant' }); setTimeout(done, 100); });
    for (let y = 0; y < document.documentElement.scrollHeight; y += 400) await step(y);
    await step(document.documentElement.scrollHeight);
    await step(0);
    // Scrolling this fast, a headless browser can skip a part's "came into
    // view" moment; show every part the way scrolling past it does.
    for (const el of document.querySelectorAll('[data-reveal]')) el.classList.add('is-in');
  })()`);
}

async function waitForLogin(page, scene) {
  const ok = await page.evaluate(waitFor(`document.body.dataset.view === 'login'`, 15000));
  if (!ok) console.warn(`  ${scene.name}: the sign-in page didn't come up (offline?); taking the shot anyway`);
}

/** The store screen on its Orders tab (or Menu), drawn as the scripts draw it. */
function storeScreen(kind) {
  return async (page, scene) => {
    const left = await page.evaluate(waitFor(`document.body.dataset.view !== 'boot'`, 15000));
    if (!left) console.warn(`  ${scene.name}: the page stayed on its opening screen (offline?); drawing over it`);
    await page.evaluate(`(${drawStore})(${JSON.stringify(kind)})`);
  };
}

/** Runs in the page: shows the store view and fills one panel. */
function drawStore(kind) {
  for (const view of document.querySelectorAll('main .view')) view.hidden = true;
  document.getElementById('view-store').hidden = false;
  document.body.dataset.view = 'store';
  document.getElementById('store-name').textContent = 'Drip & Co';
  const menu = kind === 'menu-loading';
  const panel = document.getElementById(menu ? 'panel-menu' : 'panel-orders');
  for (const p of document.querySelectorAll('#view-store .panel')) p.hidden = p !== panel;
  for (const tab of document.querySelectorAll('.tabs__tab')) {
    if (tab.id === (menu ? 'tab-menu' : 'tab-orders')) tab.setAttribute('aria-current', 'page');
    else tab.removeAttribute('aria-current');
  }

  const icon = (name, cls = '') => `<svg class="${`icon ${cls}`.trim()}" aria-hidden="true"><use href="#i-${name}"/></svg>`;
  const tools = (placeholder, value, extra) => `<div class="board__tools" role="search">`
    + `<label class="search board__search">${icon('search', 'search__icon')}`
    + `<input class="input search__input" type="search" placeholder="${placeholder}" value="${value}" autocomplete="off" aria-label="${placeholder}">`
    + `${extra}</label></div>`;
  if (menu) {
    panel.innerHTML = tools('Find an item', '', '')
      + '<div><p class="owner-note" role="status">Loading the menu…</p></div>'
      + '<nav class="pager" aria-label="Menu pages" hidden></nav>';
    return;
  }

  const query = kind === 'search' ? 'ZZZ' : '';
  const clear = `<button class="icon-btn board__clear" type="button" aria-label="Clear search"${query ? '' : ' hidden'}>${icon('close')}</button>`;
  const note = (text) => `<div class="empty board__empty"><p class="empty__text">${text}</p></div>`;
  const tone = { 'Check payment': 'chip--act', 'Ready for pickup': 'chip--ok' };
  const card = ([code, name, when, what, chip]) => `<li><button class="order-card${chip === 'Check payment' ? ' order-card--act' : ''}" type="button">`
    + `<span class="order-card__who"><strong>${code}</strong> · ${name}</span>`
    + `<span class="order-card__line">${when}</span><span class="order-card__line">${what}</span>`
    + `<span class="chip ${tone[chip] ?? ''}">${chip}</span></button></li>`;
  const column = (title, cards) => `<section class="board__col" aria-label="${title}">`
    + `<h2 class="board__title">${title}<span class="board__count">${cards.length}</span></h2>`
    + (cards.length ? `<ul class="board__list">${cards.map(card).join('')}</ul>` : '<p class="board__none">None</p>')
    + '</section>';
  const body = {
    loading: '<p class="owner-note" role="status">Loading orders…</p>',
    empty: note('No orders right now. New orders ring while this page is open.'),
    search: note('No orders with that code.'),
    busy: '<div class="board">' + [
      column('New', [['P034', 'Ana Santos', '2:30 PM', '2 items · ₱186', 'Check payment'],
        ['T512', 'Ben Lim', '3:00 PM', '1 item · ₱98', 'Waiting for payment']]),
      column('To prepare', [['K221', 'Marco Reyes', '2:45 PM', '3 items · ₱264', 'Payment confirmed']]),
      column('Preparing', []),
      column('Ready', [['B907', 'Liza Cruz', '1:50 PM', '2 items · ₱176', 'Ready for pickup']]),
      column('Done today', []),
    ].join('') + '</div>',
  }[kind];
  const sound = `<button class="btn btn--secondary" type="button" hidden>${icon('bell')}<span class="btn__label">Turn on order sound</span></button>`;
  panel.innerHTML = tools('Find by pickup code', query, clear).replace('</div>', `${sound}</div>`)
    + `<div class="board__body" aria-live="off">${body}</div>`;
}

/**
 * An order's panel open over the busy board, with the real chat
 * (js/store/chat.js) fed made-up messages: one reply that didn't go through,
 * one on its way and one being typed; or, picked up, the chat closed.
 */
function orderChat(kind) {
  return async (page, scene) => {
    await storeScreen('busy')(page, scene);
    await page.evaluate(`(${drawOrderChat})(${JSON.stringify(kind)})`);
  };
}

/** Runs in the page, over drawStore('busy'). */
async function drawOrderChat(kind) {
  const { mountChat } = await import('/js/store/chat.js');
  const { orderOf } = await import('/js/lib/orders.js');
  const ago = (min) => new Date(Date.now() - min * 60_000);
  const closed = kind === 'closed';
  const order = orderOf('o1', {
    status: closed ? 'pickedUp' : 'preparing',
    payment: { state: 'received' },
    customer: { name: 'Ana Santos', phone: '09171234567' },
    chat: { count: 4, storeUnread: 0 },
  });
  const saved = [
    { id: 'm1', from: 'customer', uid: 'c', text: 'Hi! Can the latte have less ice?', sentAt: ago(14) },
    { id: 'm2', from: 'store', uid: 's', text: 'Sure, less ice it is.', sentAt: ago(12) },
    { id: 'm3', from: 'customer', uid: 'c', text: 'Running late', sentAt: ago(5) },
    { id: 'm4', from: 'customer', uid: 'c', text: 'There in 10 minutes.\nSorry!', sentAt: ago(4) },
  ];
  let heard = null;
  let sends = 0;
  let ids = 0;
  const chat = mountChat({ user: { uid: 's' } }, 'o1', {
    newId: () => `p${++ids}`,
    listen: (onMessages) => { heard = onMessages; return () => {}; },
    // The first reply fails; the next is still on its way.
    send: () => (++sends === 1 ? Promise.reject(new Error('Not sent. Tap to try again.')) : new Promise(() => {})),
    markRead: () => Promise.resolve(),
  });

  // An unread line on a card behind the panel, as the board draws it.
  const card = [...document.querySelectorAll('.order-card')].find((c) => c.textContent.includes('K221'));
  card?.insertAdjacentHTML('beforeend', '<span class="order-card__unread">1 new message</span>');

  const icon = (name) => `<svg class="icon" aria-hidden="true"><use href="#i-${name}"/></svg>`;
  const dialog = document.createElement('dialog');
  dialog.className = 'modal order-panel';
  dialog.innerHTML = `<header class="modal__head"><h2 class="modal__title">Order <span>P034</span></h2>`
    + `<button class="icon-btn" type="button" aria-label="Close">${icon('close')}</button></header>`
    + '<div class="modal__body order-panel__body"><div class="order-panel__part">'
    + `<span class="chip${closed ? ' chip--plain' : ''}">${closed ? 'Picked up' : 'Preparing'}</span>`
    + `<div class="order-customer"><span class="order-customer__icon">${icon('user')}</span>`
    + '<div class="order-customer__who"><p class="order-customer__name">Ana Santos</p>'
    + '<p class="order-customer__phone">0917 123 4567</p></div>'
    + `<a class="btn btn--secondary btn--sm" href="#">${icon('phone')}<span class="btn__label">Call</span></a></div></div>`
    + '<div class="order-panel__part" id="shot-chat"></div>'
    + '<div class="order-panel__part"><p class="order-panel__strong">Pickup: Today · 2:30 PM</p></div></div>'
    + (closed ? '' : '<footer class="modal__foot order-panel__foot"><div class="order-next">'
      + '<button class="btn btn--primary btn--lg btn--block" type="button"><span class="btn__label">Ready for pickup</span></button>'
      + '</div></footer>');
  document.body.append(dialog);
  dialog.querySelector('#shot-chat').append(chat.el);
  dialog.showModal();
  chat.update(order);
  heard(saved);
  if (!closed) {
    const picks = chat.el.querySelectorAll('.chat__pick');
    picks[0].click();
    picks[1].click();
    await new Promise((done) => setTimeout(done, 50));
    const input = chat.el.querySelector('textarea');
    input.value = 'Your order is almost';
    input.dispatchEvent(new Event('input'));
  }
  document.activeElement?.blur();
}

const wide = { w: 1440, h: 900 };
const tablet = { w: 1024, h: 768 };
const phone = { w: 390, h: 844 };

const scenes = [
  { name: 'landing-1440', path: '/', ...wide, full: true, prepare: revealAll },
  { name: 'landing-390', path: '/', ...phone, full: true, prepare: revealAll },
  { name: 'signup-1440', path: '/signup.html', ...wide },
  { name: 'signup-1024', path: '/signup.html', ...tablet },
  { name: 'signup-390', path: '/signup.html', ...phone },
  { name: 'store-boot-1440', path: '/store.html', ...wide, hold: true },
  { name: 'manage-boot-1440', path: '/manage.html', ...wide, hold: true },
  { name: 'store-login-1440', path: '/store.html', ...wide, prepare: waitForLogin },
  { name: 'store-login-1024', path: '/store.html', ...tablet, prepare: waitForLogin },
  { name: 'store-login-390', path: '/store.html', ...phone, prepare: waitForLogin },
  { name: 'manage-login-1440', path: '/manage.html', ...wide, prepare: waitForLogin },
  { name: 'store-board-loading-1440', path: '/store.html', ...wide, prepare: storeScreen('loading') },
  { name: 'store-board-empty-1440', path: '/store.html', ...wide, prepare: storeScreen('empty') },
  { name: 'store-board-search-1440', path: '/store.html', ...wide, prepare: storeScreen('search') },
  { name: 'store-board-busy-1440', path: '/store.html', ...wide, prepare: storeScreen('busy') },
  { name: 'store-board-empty-390', path: '/store.html', ...phone, prepare: storeScreen('empty') },
  { name: 'store-menu-loading-1440', path: '/store.html', ...wide, prepare: storeScreen('menu-loading') },
  { name: 'store-order-chat-1440', path: '/store.html', ...wide, prepare: orderChat('open') },
  { name: 'store-order-chat-390', path: '/store.html', ...phone, prepare: orderChat('open') },
  { name: 'store-order-chat-closed-390', path: '/store.html', ...phone, prepare: orderChat('closed') },
];

// ---------------------------------------------------------------- DevTools protocol

class Page {
  constructor(socket) {
    this.socket = socket;
    this.next = 0;
    this.waiting = new Map();
    this.listeners = new Set();
    socket.addEventListener('message', (event) => {
      const message = JSON.parse(event.data);
      if (message.id) {
        const call = this.waiting.get(message.id);
        this.waiting.delete(message.id);
        if (message.error) call?.fail(new Error(`${call.method}: ${message.error.message}`));
        else call?.done(message.result);
      } else {
        for (const listener of this.listeners) listener(message);
      }
    });
  }

  send(method, params = {}) {
    const id = ++this.next;
    this.socket.send(JSON.stringify({ id, method, params }));
    return new Promise((done, fail) => this.waiting.set(id, { method, done, fail }));
  }

  /** Resolves when the event `method` next arrives (or after `ms`). */
  once(method, ms = 20000) {
    return new Promise((done) => {
      const timer = setTimeout(() => { this.listeners.delete(listener); done(null); }, ms);
      const listener = (message) => {
        if (message.method !== method) return;
        clearTimeout(timer);
        this.listeners.delete(listener);
        done(message.params);
      };
      this.listeners.add(listener);
    });
  }

  async evaluate(expression) {
    const { result, exceptionDetails } = await this.send('Runtime.evaluate', {
      expression, awaitPromise: true, returnByValue: true,
    });
    if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
    return result.value;
  }
}

async function connect(url) {
  const socket = new WebSocket(url);
  await new Promise((done, fail) => {
    socket.addEventListener('open', done, { once: true });
    socket.addEventListener('error', () => fail(new Error(`couldn't connect to ${url}`)), { once: true });
  });
  return socket;
}

/** The DevTools endpoint's JSON at `path`, once the browser answers. */
async function devtools(path, tries = 100) {
  for (let i = 0; i < tries; i++) {
    try {
      const response = await fetch(`http://127.0.0.1:${DEBUG_PORT}${path}`);
      if (response.ok) return await response.json();
    } catch { /* not up yet */ }
    await sleep(100);
  }
  throw new Error('the browser never opened its DevTools port');
}

// ---------------------------------------------------------------- running

function startServer() {
  const server = spawn(process.execPath, [join(site, 'tools/serve.mjs')], {
    env: { ...process.env, PORT: String(PORT) }, stdio: ['ignore', 'pipe', 'inherit'],
  });
  return new Promise((done, fail) => {
    server.on('error', fail);
    server.stdout.on('data', (chunk) => { if (String(chunk).includes('QuickServe:')) done(server); });
    server.on('exit', (code) => fail(new Error(`the server stopped (${code})`)));
  });
}

function startBrowser(profile) {
  const path = [process.env.BROWSER,
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
  ].find((p) => p && existsSync(p));
  if (!path) throw new Error('No browser found: set BROWSER to Edge or Chrome.');
  return spawn(path, [
    '--headless=new', `--remote-debugging-port=${DEBUG_PORT}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', '--disable-extensions', '--hide-scrollbars',
    '--mute-audio', 'about:blank',
  ], { stdio: 'ignore' });
}

async function shoot(page, scene) {
  await page.send('Emulation.setDeviceMetricsOverride', {
    width: scene.w, height: scene.h, deviceScaleFactor: 1, mobile: scene.w < 600,
  });
  await page.send('Emulation.setScrollbarsHidden', { hidden: true });
  await page.send('Emulation.setEmulatedMedia', {
    features: [{ name: 'prefers-reduced-motion', value: reduce ? 'reduce' : 'no-preference' }],
  });
  // Firebase's requests are held, never answered, so the page waits on its
  // opening screen. (Refused outright, /manage shows its "Couldn't open" card.)
  if (scene.hold) await page.send('Fetch.enable', { patterns: [{ urlPattern: '*gstatic.com*' }] });
  else await page.send('Fetch.disable');
  // What the page reports as an error while the scene is drawn: printed
  // after the shot, so a broken script shows up even when the picture looks
  // fine.
  const errors = [];
  const heard = ({ method, params }) => {
    if (method === 'Runtime.exceptionThrown') {
      errors.push(params.exceptionDetails.exception?.description ?? params.exceptionDetails.text);
    } else if (method === 'Runtime.consoleAPICalled' && params.type === 'error') {
      errors.push(params.args.map((a) => a.value ?? a.description ?? '').join(' '));
    } else if (method === 'Log.entryAdded' && params.entry.level === 'error') {
      errors.push(`${params.entry.text}${params.entry.url ? ` (${params.entry.url})` : ''}`);
    }
  };
  await page.send('Runtime.enable');
  await page.send('Log.enable');
  page.listeners.add(heard);
  const committed = page.once('Page.frameNavigated');
  const loaded = page.once('Page.loadEventFired');
  await page.send('Page.navigate', { url: `http://127.0.0.1:${PORT}${scene.path}` });
  if (scene.hold) {
    // Its scripts never finish loading, so there is no load event to wait for.
    await committed;
    await page.evaluate(waitFor(`document.readyState !== 'loading'`, 10000));
  } else {
    await loaded;
  }
  await scene.prepare?.(page, scene);
  await sleep(SETTLE_MS);
  page.listeners.delete(heard);
  for (const error of errors) console.warn(`  ${scene.name}: page error: ${String(error).split('\n')[0]}`);

  let clip;
  if (scene.full) {
    const { cssContentSize } = await page.send('Page.getLayoutMetrics');
    clip = { x: 0, y: 0, width: scene.w, height: Math.ceil(cssContentSize.height), scale: 1 };
  }
  const { data } = await page.send('Page.captureScreenshot', {
    format: 'png', ...(clip && { clip, captureBeyondViewport: true }),
  });
  const name = `${scene.name}${reduce ? '-reduce' : ''}.png`;
  writeFileSync(join(out, name), Buffer.from(data, 'base64'));
  console.log(`wrote ../build/web-shots/${name}`);
}

async function main() {
  const chosen = only ? scenes.filter((s) => s.name === only) : scenes;
  if (!chosen.length) throw new Error(`No scene called ${only}. Scenes: ${scenes.map((s) => s.name).join(', ')}`);
  mkdirSync(out, { recursive: true });

  const profile = mkdtempSync(join(tmpdir(), 'quickserve-shots-'));
  let server;
  let browser;
  let socket;
  try {
    server = await startServer();
    browser = startBrowser(profile);
    let target;
    for (let i = 0; i < 50 && !target; i++) {
      target = (await devtools('/json/list')).find((t) => t.type === 'page');
      if (!target) await sleep(100);
    }
    if (!target) throw new Error('the browser opened no page');
    socket = await connect(target.webSocketDebuggerUrl);
    const page = new Page(socket);
    await page.send('Page.enable');
    await page.send('Network.enable');
    await page.send('Network.setCacheDisabled', { cacheDisabled: true });
    for (const scene of chosen) await shoot(page, scene);
  } finally {
    try {
      const { webSocketDebuggerUrl } = await devtools('/json/version', 5);
      const control = new Page(await connect(webSocketDebuggerUrl));
      await Promise.race([control.send('Browser.close'), sleep(3000)]);
    } catch { /* the browser is already gone */ }
    socket?.close();
    if (browser && browser.exitCode === null) {
      await Promise.race([new Promise((done) => browser.once('exit', done)), sleep(3000)]);
      if (browser.exitCode === null) browser.kill();
    }
    server?.kill();
    await sleep(300);
    try { rmSync(profile, { recursive: true, force: true }); } catch { /* still in use; the OS cleans temp */ }
  }
}

main().then(() => process.exit(0), (error) => {
  console.error(error.message);
  process.exit(1);
});
