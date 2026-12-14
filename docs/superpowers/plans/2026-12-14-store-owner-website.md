# Store Owners on the Website Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A `/store` page where a store owner signs in with their app account and runs their store: a live orders board, menu sold-out switches, and store settings.

**Architecture:** One new page (`store.html` + `js/store.js`) that loads only the public Firebase settings. Pure logic (order words, board sections, change maps, pickup codes, settings checks) lives in `js/lib/` modules tested with `node --test`; each screen is a small DOM module under `js/store/`. Every write goes straight to Firestore under the existing owner rules (`isMember(storeId)`); no rule changes.

**Tech Stack:** Plain HTML/CSS, ES modules, Firebase JS SDK 11.10.0 from `https://www.gstatic.com/firebasejs/11.10.0/`, `node --test`.

**Spec:** `docs/superpowers/specs/2026-12-14-store-owner-website-design.md`

## Global Constraints

- `store.html` and everything it imports never load `js/firebase/firebase-config.js`; use `js/firebase/firebase-public.js` (`firebaseConfig`, `databaseId = 'default'`).
- No change to `firestore.rules` or `firestore.indexes.json`.
- Same words as the app: status chips, button labels, messages below are copied from `lib/order/order_record.dart`, `lib/store_side/store_order_screen.dart`, `lib/order/order_repository.dart`, `lib/store_side/store_settings.dart`.
- Messages: `NOT_SAVED = 'Not saved. Check your connection and try again.'`, `ORDER_CHANGED = 'This order changed before your tap went through. It now shows the latest.'`, `GCASH_NUMBER = 'Enter the 11-digit GCash number, starting with 09'`, `REASON_ERROR = 'Give a reason (up to 120 characters)'`.
- Reasons and payment notes: trimmed, 1–120 characters (`MAX_REASON = 120`), never cut inside a surrogate pair.
- Time is Manila (UTC+8, no DST) for "Today", "Done today" and pickup labels.
- Every write: `updatedAt: serverTimestamp()`. Order changes in `runTransaction` that re-reads the order and writes only if status and payment state still match what the owner saw.
- Style: reuse `css/styles.css` tokens and classes (`btn`, `btn--primary`, `btn--secondary`, `field`, `field__label`, `field__error`); new rules in `css/store.css` only.
- Element building with an `h(tag, props, ...children)` helper (same behaviour as the one at the top of `js/manage.js`); never `innerHTML` with order or customer text.

## Review Focus

- **An order changes while its panel is open** (customer cancels, another device confirms): the panel re-renders from the live order; a tap on a stale button shows `ORDER_CHANGED` and writes nothing. Test: `changeOrder` refuses when `stillAsSeen` is false (Task 1 tests `stillAsSeen`; Task 5 step checks the panel by hand).
- **Sound blocked by the browser until a click**: the first ring attempt that fails shows a "Turn on order sound" button; clicking it plays nothing loud and enables later rings. Hand check in Task 4.
- **Signed-in account with no store, or a members doc for a deleted store**: no store → the "link it in the app" message; a missing store doc is skipped in the picker. Test in Task 3 (`pickStores`).
- **Search text with lowercase or spaces** ("p 034"): matches code `P034`. Test in Task 1 (`boardSections`).
- **Old order with no `payment` field, unknown status, missing `updatedAt`**: reads as payment due / status sent; not in Done today. Test in Task 1 (`orderOf`, `boardSections`).

---

### Task 1: Order logic shared by the board and the panel

**Files:**
- Create: `Products/js/lib/orders.js`
- Test: `Products/test/orders.test.mjs`

**Interfaces:**
- Produces (all named exports):
  - `pickupCode(id: string): string`
  - `orderOf(id: string, data: object): Order` where `Order = {id, uid, storeId, storeName, customerName, customerPhone, items: Item[], total: number, asap: boolean, pickupAt: Date, status: string, payment: string, paymentRef: string|null, paymentNote: string|null, reason: string|null, createdAt: Date|null, updatedAt: Date|null, code: string, itemCount: number}`; `Item = {name, qty, unitPrice, lineTotal, note, size: {name, price}|null, choices: {group,name,price}[], addons: {group,name,price}[]}`. Firestore Timestamps are read via `.toDate()` when present.
  - `CURRENT = ['sent', 'confirmed', 'preparing', 'ready']`, `isCurrent(order): boolean`
  - `storeChip(order): string`
  - `manilaMidnight(now: Date): Date`, `pickupShort(at: Date, now: Date): string`, `pickupLong(order, now: Date): string`
  - `boardSections(orders: Order[], midnight: Date, query: string): {title: string, orders: Order[]}[]` (always 5 entries)
  - `nextStep(order): {waiting: string|null, forward: {label: string, change: object}|null, canReject: boolean, canDecline: boolean}`
  - `confirmPaymentChange(o)`, `rejectPaymentChange(o, note)`, `startPreparingChange()`, `readyChange()`, `pickedUpChange()`, `declineChange(reason)`: plain objects without `updatedAt`
  - `clipReason(text: string): string|null` (null when empty after trim)
  - `stillAsSeen(seen, current): boolean`, `mergeOrders(a: Order[], b: Order[]): Order[]`
  - `shouldRing(seen: Map<string,{status,payment}>|null, orders: Order[]): boolean`
  - `itemLine(item): string`, `pesos(n): string`, `itemCount(n): string`
  - `DECLINE_REASONS = ['Sold out', 'Too busy', 'Store closed', 'Not picked up']`, `MAX_REASON = 120`, and the four messages from Global Constraints.

- [ ] **Step 1: Write the failing tests** in `Products/test/orders.test.mjs`:

```js
import { test } from 'node:test';
import assert from 'node:assert/strict';
import * as o from '../js/lib/orders.js';

const at = (iso) => ({ toDate: () => new Date(iso) });
const order = (id, data = {}) => o.orderOf(id, {
  storeId: 's', storeName: 'Drip & Co', customer: { name: 'Ana Santos', phone: '09171234567' },
  items: [{ name: 'Latte', qty: 2, unitPrice: 120, lineTotal: 240 }], total: 240,
  pickup: { asap: false, at: at('2026-12-14T06:30:00Z') }, status: 'sent', ...data,
});

test('pickup codes match the app', () => {
  assert.equal(o.pickupCode('o1'), 'P034');
  assert.equal(o.pickupCode('o23'), 'P083');
  assert.equal(o.pickupCode('abc'), 'M680');
  assert.equal(o.pickupCode('Xq9vK2mPz1LwR7tY8uNb'), 'Y306');
});

test('an old order with no payment and an unknown status reads as sent and due', () => {
  const x = o.orderOf('o1', { status: 'weird' });
  assert.equal(x.status, 'sent');
  assert.equal(x.payment, 'due');
  assert.equal(x.updatedAt, null);
  assert.equal(x.itemCount, 0);
});

test('store chips', () => {
  assert.equal(o.storeChip(order('a')), 'Waiting for payment');
  assert.equal(o.storeChip(order('a', { payment: { state: 'checking' } })), 'Check payment');
  assert.equal(o.storeChip(order('a', { payment: { state: 'rejected', note: 'x' } })), 'Payment not found');
  assert.equal(o.storeChip(order('a', { status: 'confirmed' })), 'Payment confirmed');
  assert.equal(o.storeChip(order('a', { status: 'ready' })), 'Ready for pickup');
  assert.equal(o.storeChip(order('a', { status: 'declined' })), 'Declined');
});

test('Manila midnight and pickup labels', () => {
  const now = new Date('2026-12-14T02:00:00Z'); // 10:00 AM Manila
  assert.equal(o.manilaMidnight(now).toISOString(), '2026-12-13T16:00:00.000Z');
  assert.equal(o.pickupShort(new Date('2026-12-14T06:30:00Z'), now), '2:30 PM');
  assert.equal(o.pickupShort(new Date('2026-12-15T02:00:00Z'), now), 'Tomorrow · 10:00 AM');
  assert.equal(o.pickupShort(new Date('2026-12-18T04:00:00Z'), now), 'Fri 18 Dec · 12:00 PM');
});

test('board sections: by status, soonest pickup first; Done today since midnight, latest first', () => {
  const midnight = new Date('2026-12-13T16:00:00Z');
  const list = [
    order('late', { pickup: { asap: false, at: at('2026-12-14T09:00:00Z') } }),
    order('soon', { pickup: { asap: false, at: at('2026-12-14T03:00:00Z') } }),
    order('prep', { status: 'preparing' }),
    order('done1', { status: 'pickedUp', updatedAt: at('2026-12-14T01:00:00Z') }),
    order('done2', { status: 'declined', updatedAt: at('2026-12-14T03:00:00Z') }),
    order('yesterday', { status: 'pickedUp', updatedAt: at('2026-12-13T10:00:00Z') }),
    order('nostamp', { status: 'cancelled' }),
  ];
  const s = o.boardSections(list, midnight, '');
  assert.deepEqual(s.map((x) => x.title), ['New', 'To prepare', 'Preparing', 'Ready', 'Done today']);
  assert.deepEqual(s[0].orders.map((x) => x.id), ['soon', 'late']);
  assert.deepEqual(s[2].orders.map((x) => x.id), ['prep']);
  assert.deepEqual(s[4].orders.map((x) => x.id), ['done2', 'done1']);
});

test('search ignores case and spaces', () => {
  const s = o.boardSections([order('o1')], new Date(0), ' p 0 ');
  assert.deepEqual(s[0].orders.map((x) => x.id), ['o1']); // P034
  assert.equal(o.boardSections([order('o1')], new Date(0), 'Q').every((x) => x.orders.length === 0), true);
});

test('next step for each state', () => {
  assert.deepEqual(o.nextStep(order('a')), { waiting: "Waiting for the customer's payment.", forward: null, canReject: false, canDecline: true });
  const checking = o.nextStep(order('a', { payment: { state: 'checking', ref: '123' } }));
  assert.equal(checking.forward.label, 'Payment received');
  assert.deepEqual(checking.forward.change, { status: 'confirmed', payment: { state: 'received', ref: '123' } });
  assert.equal(checking.canReject, true);
  assert.equal(o.nextStep(order('a', { payment: { state: 'rejected' } })).waiting, 'Waiting for the customer to send the receipt again.');
  assert.deepEqual(o.nextStep(order('a', { status: 'confirmed' })).forward, { label: 'Start preparing', change: { status: 'preparing' } });
  assert.deepEqual(o.nextStep(order('a', { status: 'preparing' })).forward, { label: 'Ready for pickup', change: { status: 'ready' } });
  assert.deepEqual(o.nextStep(order('a', { status: 'ready' })).forward, { label: 'Picked up', change: { status: 'pickedUp' } });
  assert.deepEqual(o.nextStep(order('a', { status: 'pickedUp' })), { waiting: null, forward: null, canReject: false, canDecline: false });
});

test('reasons are trimmed, capped at 120, and never split an emoji', () => {
  assert.equal(o.clipReason('   '), null);
  assert.equal(o.clipReason('  Too busy '), 'Too busy');
  assert.equal(o.clipReason('a'.repeat(200)).length, 120);
  assert.equal(o.clipReason('a'.repeat(119) + '😀').length, 119);
  assert.deepEqual(o.declineChange(' Sold out '), { status: 'declined', reason: 'Sold out' });
  assert.deepEqual(o.rejectPaymentChange(order('a', { payment: { state: 'checking' } }), 'No match'),
    { payment: { state: 'rejected', note: 'No match' } });
});

test('still as seen, merge, ring', () => {
  const a = order('a', { payment: { state: 'checking' } });
  assert.equal(o.stillAsSeen(a, order('a', { payment: { state: 'checking' } })), true);
  assert.equal(o.stillAsSeen(a, order('a', { status: 'cancelled', payment: { state: 'checking' } })), false);
  assert.deepEqual(o.mergeOrders([order('a')], [order('a'), order('b')]).map((x) => x.id), ['a', 'b']);
  assert.equal(o.shouldRing(null, [order('a')]), false);                 // first list never rings
  const seen = new Map([['a', { status: 'sent', payment: 'due' }]]);
  assert.equal(o.shouldRing(seen, [order('a')]), false);
  assert.equal(o.shouldRing(seen, [order('a'), order('b')]), true);       // a new order
  assert.equal(o.shouldRing(seen, [a]), true);                            // a receipt came in
  assert.equal(o.shouldRing(seen, [order('c', { status: 'pickedUp' })]), false);
});

test('item lines and money', () => {
  const it = o.orderOf('x', { items: [{ name: 'Latte', qty: 2, size: { name: 'Large', price: 20 },
    choices: [{ group: 'Milk', name: 'Oat', price: 0 }], addons: [{ group: 'Add-ons', name: 'Extra shot', price: 30 }],
    note: 'less ice', lineTotal: 340 }] }).items[0];
  assert.equal(o.itemLine(it), '2 × Latte · Large · Oat · + Extra shot');
  assert.equal(o.pesos(1240), '₱1,240');
  assert.equal(o.itemCount(1), '1 item');
  assert.equal(o.itemCount(3), '3 items');
});
```

- [ ] **Step 2: Run them and see them fail**

Run (from `Products/`): `node --test test/orders.test.mjs`
Expected: FAIL, cannot find module `../js/lib/orders.js`.

- [ ] **Step 3: Implement `Products/js/lib/orders.js`**

Port from `lib/order/order_record.dart` and `lib/order/pickup.dart`. The pickup code hash in JS:

```js
const LETTERS = 'ABCDEFGHJKLMNPQRSTUVWXYZ'; // no I or O
export function pickupCode(id) {
  let h = 0x811c9dc5;
  for (let i = 0; i < id.length; i++) {      // UTF-16 code units, like Dart
    h ^= id.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return LETTERS[h % 24] + String(Math.floor(h / 24) % 1000).padStart(3, '0');
}
```

Manila wall time = `new Date(t + 8 h)` read with `getUTC*`. `pickupLong` is the app's `pickupLabel` ("As soon as possible · about 2:45 PM" or "Tue 16 Dec · 2:30 PM"). Search: `query.replace(/\s/g, '').toUpperCase()`, then `code.startsWith(query)`. Done today = not current and `updatedAt >= midnight`. `rejectPaymentChange`/`confirmPaymentChange` keep `ref` only when the order has one. `pesos` uses `toLocaleString('en-PH')`.

- [ ] **Step 4: Run them and see them pass**

Run: `node --test test/orders.test.mjs`
Expected: all tests pass.

- [ ] **Step 5: Commit**

```bash
git add Products/js/lib/orders.js Products/test/orders.test.mjs
git commit -m "Website: order logic for the store owner page"
```

### Task 2: Settings checks

**Files:**
- Create: `Products/js/lib/owner-settings.js`
- Test: `Products/test/owner-settings.test.mjs`

**Interfaces:**
- Produces: `gcashNumber(text: string): string|null`, `wholeIn(text: string, min: number, max: number): number|null`, `PREP = {min: 1, max: 240}`, `LEAD = {min: 0, max: 30}`, `GCASH_NUMBER` (message), `formatPhone(n: string): string`.

- [ ] **Step 1: Write the failing tests**

```js
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { gcashNumber, wholeIn, formatPhone } from '../js/lib/owner-settings.js';

test('GCash numbers: 11 digits from 09, spaces and dashes allowed', () => {
  assert.equal(gcashNumber('0945 571 5151'), '09455715151');
  assert.equal(gcashNumber('0945-571-5151'), '09455715151');
  assert.equal(gcashNumber('+639455715151'), null);
  assert.equal(gcashNumber('0845 571 5151'), null);
  assert.equal(gcashNumber('0945 571 515'), null);
});

test('whole numbers in a range', () => {
  assert.equal(wholeIn(' 15 ', 1, 240), 15);
  assert.equal(wholeIn('0', 1, 240), null);
  assert.equal(wholeIn('241', 1, 240), null);
  assert.equal(wholeIn('2.5', 0, 30), null);
  assert.equal(wholeIn('', 0, 30), null);
  assert.equal(wholeIn('0', 0, 30), 0);
});

test('phone numbers show in groups, as the app does', () => {
  assert.equal(formatPhone('09455715151'), '0945 571 5151');
});
```

- [ ] **Step 2: Run, expect FAIL** (`node --test test/owner-settings.test.mjs`: module not found).
- [ ] **Step 3: Implement** the four exports. `gcashNumber` matches the app (`lib/store_side/store_settings.dart:148`): strip `[\s-]`, then `^09\d{9}$`.
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `git add Products/js/lib/owner-settings.js Products/test/owner-settings.test.mjs && git commit -m "Website: settings checks for the store owner page"`

### Task 3: The page, sign-in and choosing a store

**Files:**
- Create: `Products/store.html`, `Products/css/store.css`, `Products/js/store.js`, `Products/js/lib/dom.js`, `Products/js/lib/owner-stores.js`
- Test: `Products/test/owner-stores.test.mjs`; Modify: `Products/test/public-pages.test.mjs`

**Interfaces:**
- Produces:
  - `js/lib/dom.js`: `h(tag, props, ...children): HTMLElement`, `$(id): HTMLElement`, `show(el, on): void`
  - `js/lib/owner-stores.js`: `pickStores(memberDocs: {storeId: string}[], stores: Map<string, {name: string}>): {id, name}[]` (deduped, missing stores dropped, sorted by name); `NOT_LINKED` message.
  - `js/store.js` keeps `ctx = {db, auth, user, storeId, store}` and calls `mountBoard(el, ctx)`, `mountMenu(el, ctx)`, `mountSettings(el, ctx)` from `js/store/board.js`, `js/store/menu.js`, `js/store/settings.js`; each returns `{stop(): void}` (stops its listeners). Tasks 4–7 create those modules; until then `store.js` imports them and they may be stubs that render "Coming soon".
- Consumes: `firebaseConfig`, `databaseId` from `js/firebase/firebase-public.js`; `accountMessage` from `js/lib/account-errors.js` for sign-in errors.

- [ ] **Step 1: Write the failing tests**

In `test/owner-stores.test.mjs`:

```js
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pickStores } from '../js/lib/owner-stores.js';

test('stores the owner is linked to, by name; gone stores and repeats dropped', () => {
  const stores = new Map([['drip', { name: 'Drip & Co' }], ['abe', { name: "Abe's Grill" }]]);
  assert.deepEqual(pickStores([{ storeId: 'drip' }, { storeId: 'gone' }, { storeId: 'abe' }, { storeId: 'drip' }], stores),
    [{ id: 'abe', name: "Abe's Grill" }, { id: 'drip', name: 'Drip & Co' }]);
  assert.deepEqual(pickStores([], stores), []);
});
```

In `test/public-pages.test.mjs`, change the list to `['index.html', 'signup.html', 'download.html', 'store.html']`.

- [ ] **Step 2: Run, expect FAIL** (`node --test test/owner-stores.test.mjs test/public-pages.test.mjs`).

- [ ] **Step 3: Build the page**

`store.html` follows `signup.html`'s head (icon, font preload, gstatic modulepreloads, `css/styles.css`, then `css/store.css`). Views, one shown at a time:
- **Sign in**: Email, Password, "Sign in" (`btn btn--primary btn--lg btn--block`), the line "Use the email and password you use in the QuickServe app." and a link back to `/`.
- **Not linked**: `NOT_LINKED = "This account isn't linked to a store yet. In the QuickServe app, open Profile, tap I run a store and type the invite code from QuickServe."`, with Sign out.
- **Pick a store** (only when 2+): a list of store buttons.
- **Store**: a top bar with the store name, a "Switch store" link when 2+, Sign out; tabs **Orders**, **Menu**, **Settings** (address `#/orders`, `#/menu`, `#/settings`; default Orders); one panel per tab.
- Loading / error states use the words "Loading…" and "Couldn't load. Check your connection." with Try again.

`js/store.js`: `onAuthStateChanged`; signed in → `getDocs(query(collection(db,'members'), where('uid','==',uid)))`, then `getDoc(stores/{id})` for each, `pickStores`. The chosen store id is kept in `localStorage['qs-owner-store']` and reused when still in the list. On switching store or signing out, `stop()` every mounted screen. The store name comes from a live `onSnapshot(stores/{id})`, which also gives `ctx.store` to Settings.

- [ ] **Step 4: Run, expect PASS** (`node --test test/owner-stores.test.mjs test/public-pages.test.mjs`).
- [ ] **Step 5: Check by hand**: `node tools/serve.mjs`, open http://localhost:5173/store, sign in with a customer account that has no store (expect the Not linked message) and with an owner account (expect the Orders tab).
- [ ] **Step 6: Commit** the five new files and the two tests: `git commit -m "Website: store owner sign-in at /store"`

### Task 4: Orders board

**Files:**
- Create: `Products/js/store/board.js`, `Products/js/lib/ring.js`
- Modify: `Products/css/store.css`

**Interfaces:**
- Consumes: Task 1 (`orderOf`, `mergeOrders`, `boardSections`, `storeChip`, `pickupShort`, `itemCount`, `pesos`, `shouldRing`, `manilaMidnight`, `CURRENT`), Task 3 (`h`, `ctx`).
- Produces: `mountBoard(el: HTMLElement, ctx): {stop(): void}`; `ring(): Promise<boolean>` in `js/lib/ring.js` (false when the browser blocked sound); calls `openOrder(orderId, ctx)` from Task 5's `js/store/order-panel.js`.

- [ ] **Step 1: Build the board**
- Two `onSnapshot` queries, as in `lib/order/order_repository.dart:202`: `where('storeId','==',id), where('status','in',CURRENT)` and `where('storeId','==',id), where('updatedAt','>=', Timestamp.fromDate(manilaMidnight(now)))`. Merge with `mergeOrders(first, second)`. At Manila midnight (check once a minute), restart the second query with the new midnight.
- Above the board: the search field "Find by pickup code" with a clear button.
- Five columns side by side on wide screens (≥ 1000 px), stacked below that; each column heading shows its count; empty columns show "None". Cards: "P034 · Ana Santos", the pickup time, "2 items · ₱240", the chip. A card is a `<button>` that calls `openOrder`.
- Empty store: "No orders right now. New orders ring while this page is open." No match: "No orders with that code."
- Ringing: keep `seen` (null until the first list); after each list, `if (shouldRing(seen, orders)) ring()`; then update `seen`. `ring()` plays a short two-tone chime with Web Audio (no sound file). If it returns false, show "Turn on order sound" (a `btn--secondary`); its click resumes the audio context and hides it.
- The browser tab title becomes `(N) Orders · QuickServe` where N = orders in New with payment `checking`; plain `Orders · QuickServe` when 0.
- Errors: "Couldn't load the orders. Check your connection." with Try again (restarts both queries).

- [ ] **Step 2: Check by hand** with an owner account and the app on a phone: place an order in the app; it appears under New within seconds and the chime plays; search "p0" narrows the board; reload the page without clicking, place another order: "Turn on order sound" shows.
- [ ] **Step 3: Run all website tests**: `node --test` (from `Products/`). Expected: pass.
- [ ] **Step 4: Commit** `git add Products/js/store/board.js Products/js/lib/ring.js Products/css/store.css && git commit -m "Website: live orders board for store owners"`

### Task 5: One order: details, receipt and next steps

**Files:**
- Create: `Products/js/store/order-panel.js`
- Modify: `Products/css/store.css`

**Interfaces:**
- Consumes: Task 1 (`orderOf`, `nextStep`, change maps, `clipReason`, `stillAsSeen`, `DECLINE_REASONS`, `itemLine`, `pickupLong`, the messages), Task 3 (`h`, `ctx`).
- Produces: `openOrder(orderId: string, ctx): void`; `changeOrder(db, seen: Order, change: object): Promise<void>` (throws `Error(ORDER_CHANGED)` or `Error(NOT_SAVED)`).

- [ ] **Step 1: Build the panel** as a `<dialog>` (side panel on wide screens, full screen on narrow), titled "Order P034", live from `onSnapshot(orders/{id})`; closing stops the listener.
- Shows: chip; customer name with a `tel:` "Call" link; pickup (`pickupLong`); each item (`itemLine`, its note in italics, its line total); total; payment box: GCash ref when given, the rejection note when rejected; decline reason when declined.
- Receipt (when payment is `checking`, `received` or `rejected`): `getDoc(orders/{id}/files/receipt)`, `data.toUint8Array()` → `Blob` with its `type` → object URL in an `<img>` 160×220, `object-fit: contain`; click opens it large in a second `<dialog>` with Close. "Loading the receipt…" / "Couldn't load the receipt." + Try again. Revoke object URLs on close.
- Buttons from `nextStep`: `waiting` text; `forward` as `btn--primary`; "Payment not found" (`btn--secondary`) when `canReject`; "Decline order" (red text button) when `canDecline`. All disabled while a change is on its way.
- Reasons: a `<dialog>` with the title ("Why couldn't you find the payment?" or "Why are you declining?"), quick-pick chips (`DECLINE_REASONS`, decline only) that fill the field, a `maxlength=120` field labelled "Reason", Cancel and Send. Send with `clipReason(...) === null` shows `REASON_ERROR`.
- `changeOrder`: `runTransaction`: get the order; if missing or `!stillAsSeen(seen, orderOf(...))` → throw `ORDER_CHANGED`; else `tx.update(ref, {...change, updatedAt: serverTimestamp()})`. Any Firebase error or a 15 s timeout → `NOT_SAVED`. Errors show in a line under the buttons.

- [ ] **Step 2: Check by hand**, with the app on a phone as the customer: send a receipt → open the order on the website → receipt shows and enlarges → Payment received → Start preparing → Ready for pickup → Picked up; the phone follows each step. On a second order: Payment not found with a reason → the phone shows it. On a third: open it on the website, cancel it on the phone, then press Decline on the website → `ORDER_CHANGED` shows and the panel shows Cancelled.
- [ ] **Step 3: Run** `node --test`. Expected: pass.
- [ ] **Step 4: Commit** `git commit -m "Website: order details and next steps for store owners"` (the panel and the CSS).

### Task 6: Menu switches

**Files:**
- Create: `Products/js/store/menu.js`; Modify: `Products/css/store.css`

**Interfaces:**
- Consumes: `menuOrder` from `js/lib/stores.js`, `h`, `ctx`.
- Produces: `mountMenu(el, ctx): {stop(): void}`.

- [ ] **Step 1: Build it**: live `onSnapshot(collection(stores/{id}/menu))`, grouped under each item's `section` (in the order of `ctx.store.menuSections`, then any others), sorted with `menuOrder`. A row: name, price, and a switch (`role="switch"`, `aria-checked`) labelled "Available" / "Sold out" (`available !== false` is available). A flip: `updateDoc(item, {available, updatedAt: serverTimestamp()})`; the switch shows the new state at once and goes back with `NOT_SAVED` under the row if the write fails. Search box "Find an item".
- [ ] **Step 2: Check by hand**: flip an item sold out; the app's store page shows it sold out.
- [ ] **Step 3: Run** `node --test`; **Step 4: Commit** `git commit -m "Website: menu sold-out switches for store owners"`.

### Task 7: Store settings

**Files:**
- Create: `Products/js/store/settings.js`; Modify: `Products/css/store.css`

**Interfaces:**
- Consumes: Task 2 (`gcashNumber`, `wholeIn`, `PREP`, `LEAD`, `GCASH_NUMBER`, `formatPhone`), `h`, `ctx` (live `ctx.store`).
- Produces: `mountSettings(el, ctx): {stop(): void}`.

- [ ] **Step 1: Build it**, three cards:
- **Taking orders**: switch "Pause new orders" with "Customers can't send new orders while this is on." → `updateDoc(store, {paused, updatedAt})`.
- **Timing**: "Preparation time (minutes)" (1–240) and "Order ahead (days)" (0–30, 0 means same day only), one Save button; invalid → "Enter a whole number from 1 to 240" / "Enter a whole number from 0 to 30"; saved → "Saved".
- **GCash**: current QR picture (from `stores/{id}/images/{gcash.qr.id}`, as in Task 5's receipt) or "No QR yet"; "Choose QR picture" (file input, `image/*`); "GCash number" and "Name on GCash" (1–60 characters); Save. With no QR and none chosen: "Choose your GCash QR picture". The chosen picture is drawn on a canvas at most 1024 px on its longest side and saved as `image/jpeg` at quality 0.9, stepping the quality down by 0.1 to 0.5 until the bytes are ≤ 614 400; still too big → "That picture is too big. Try a screenshot instead." Save is one `runTransaction`: new `images/{auto}` doc `{data: Bytes.fromUint8Array(bytes), type: 'image/jpeg', w, h, alt: 'GCash QR for <store name>', createdAt: serverTimestamp()}`, delete the old QR image doc, update `gcash: {qr: {id, w, h, alt}, number, name}` and `updatedAt`. Saved → "GCash details saved".
- Every write failure shows `NOT_SAVED` in that card.
- [ ] **Step 2: Check by hand**: pause → the app shows the store paused; set preparation time 20 → the app's checkout says "about 20 min"; save a new QR → the app's pay card shows it.
- [ ] **Step 3: Run** `node --test`; **Step 4: Commit** `git commit -m "Website: store settings for store owners"`.

### Task 8: Links and notes

**Files:**
- Modify: `Products/index.html` (lines 62, 241, 308), `Products/README.md`, `Products/tools/serve.mjs` (header comment and start-up line)

- [ ] **Step 1:** In `index.html`, the three public owner links go to `/store`: the top bar button and the footer link read "Store owner sign in", the section button reads "Sign in to run your store". (`/manage` stays reachable by its address for QuickServe staff; it is not online.)
- [ ] **Step 2:** README: add `/store` to the table ("Run your store: orders, menu, settings" — store owners linked in the app) and a short "Store owners" section: who can sign in (an app account linked with an invite code), what each tab does, that it goes online with the public pages, and that ringing needs the page open and one click.
- [ ] **Step 3:** `serve.mjs`: list `/store` in the header comment and print it on start.
- [ ] **Step 4: Run** `node --test` from `Products/`. Expected: pass, including `store.html never loads firebase-config.js`.
- [ ] **Step 5: Commit** `git commit -m "Website: link store owners to /store"`.

Putting the page online (`npx firebase-tools deploy --only hosting`) is **not** part of this plan; it is done only when the user asks.
