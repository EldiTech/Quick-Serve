# Store Owner Website: Deferred Minors Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the five minor issues left from the `/store` build: the empty-name card, saves that go through after "Not saved", the enlarged receipt going blank, a deleted store leaving its screens running, and the landing page's owner section describing the wrong tool.

**Architecture:** Two small pure helpers (`cardTitle` in `js/lib/orders.js`, `withDeadline` in a new `js/lib/deadline.js`), each tested with `node --test`. The rest are focused edits to the existing `/store` screen modules and to `index.html`. No change to `firestore.rules`, `firestore.indexes.json` or the Flutter app.

**Tech Stack:** Plain HTML/CSS, ES modules, Firebase JS SDK 11.10.0 from gstatic, `node --test` (run from `Products/`).

**Spec:** `docs/superpowers/specs/2026-12-14-store-owner-website-design.md` (the original design). This plan fixes the "Deferred minors" from executing `docs/superpowers/plans/2026-12-14-store-owner-website.md`.

## Global Constraints

- Work on branch `store-owner-website` (not merged yet). Never commit the user's uncommitted edits: commit with explicit paths (`git commit -- <paths>`). None of the files below has uncommitted user edits today; check `git status` before each commit.
- `store.html` and its imports still never load `js/firebase/firebase-config.js`; `test/hosting.test.mjs` and `test/public-pages.test.mjs` must stay green.
- Messages stay as they are: `NOT_SAVED = 'Not saved. Check your connection and try again.'`, `ORDER_CHANGED = 'This order changed before your tap went through. It now shows the latest.'`.
- Time limit for every save stays 15 s (`15_000`).
- Elements are built with `h()` from `js/lib/dom.js`; never `innerHTML` with order or customer text.
- The Flutter app is out of scope, although it also shows "P034 · " and reports a late save as not saved. Mention this in the final message; don't change `lib/`.

## Review Focus

- **A late success after the owner acted again** (flipped the same switch back, pressed Save again): the late result must not clear or overwrite the newer attempt's message. Test: Task 2, "a newer attempt wins" (hand check via the per-item token).
- **A late failure after the timeout**: "Not saved" stays; nothing flips. Test: Task 2 `withDeadline` "late failure calls onLate(false)".
- **A name of only spaces** (`'   '`): the card reads "P034". Test: Task 1.
- **The panel closes while the large receipt is open** (store switch, sign out, Esc on the panel): the large view closes too and its picture URL is released. Hand check in Task 3.
- **A store deleted while one of its orders is open in the panel**: the panel closes along with the board. Hand check in Task 4.

---

### Task 1: An order with no name shows just its code

**Files:**
- Modify: `Products/js/lib/orders.js`, `Products/js/store/board.js` (the `card()` function)
- Test: `Products/test/orders.test.mjs`

**Interfaces:**
- Produces: `cardTitle(order): string` exported from `js/lib/orders.js`: `"P034 · Ana Santos"`, or `"P034"` when `customerName.trim()` is empty.

- [ ] **Step 1: Write the failing test** (append to `test/orders.test.mjs`):

```js
test('a card shows the code and name, or just the code when there is no name', () => {
  assert.equal(o.cardTitle(order('o1')), 'P034 · Ana Santos');
  assert.equal(o.cardTitle(order('o1', { customer: { name: '   ', phone: '' } })), 'P034');
  assert.equal(o.cardTitle(o.orderOf('o1', {})), 'P034');
});
```

- [ ] **Step 2: Run, expect FAIL**: `node --test test/orders.test.mjs` → `o.cardTitle is not a function`.
- [ ] **Step 3: Implement** `cardTitle` in `orders.js`. In `board.js` `card()`, keep the bold code: render `h('strong', {}, o.code)` followed by `` ` · ${name}` `` only when `o.customerName.trim()` is not empty, so the visible text always equals `cardTitle(o)`.
- [ ] **Step 4: Run, expect PASS**: `node --test test/orders.test.mjs`.
- [ ] **Step 5: Commit**: `git add Products/js/lib/orders.js Products/test/orders.test.mjs Products/js/store/board.js && git commit -m "Website: an order with no name shows just its pickup code" -- Products/js/lib/orders.js Products/test/orders.test.mjs Products/js/store/board.js`

### Task 2: A save that goes through late corrects its own message

**Files:**
- Create: `Products/js/lib/deadline.js`
- Test: `Products/test/deadline.test.mjs`
- Modify: `Products/js/store/save.js`, `Products/js/store/order-panel.js` (`changeOrder`, `send`), `Products/js/store/menu.js` (`flip`), `Products/js/store/settings.js` (pause, timing and GCash saves; delete its local `inTime`)

**Interfaces:**
- Produces:
  - `withDeadline(work: Promise<T>, ms: number, onLate?: (ok: boolean, value?: T) => void): Promise<T>` in `js/lib/deadline.js`. It settles like `work` when `work` settles within `ms`. Otherwise it rejects with `Error('timeout')` at `ms`, and calls `onLate(true, value)` or `onLate(false)` once `work` settles. `onLate` is never called when `work` settles in time.
  - `saveFields(db, ref, fields, onLate?: (ok: boolean) => void): Promise<void>` in `js/store/save.js`. Same as today, with `onLate` passed through.
  - `changeOrder(db, seen, change, onLate?: (ok: boolean, moved?: boolean) => void): Promise<void>` in `js/store/order-panel.js`. Same as today, with `onLate` passed through. `moved` is the transaction's result (true = someone moved the order first).

- [ ] **Step 1: Write the failing tests** in `test/deadline.test.mjs`:

```js
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { withDeadline } from '../js/lib/deadline.js';

const after = (ms, fn) => new Promise((res, rej) => setTimeout(() => fn(res, rej), ms));

test('in time: settles like the work, onLate never called', async () => {
  let late = 0;
  assert.equal(await withDeadline(after(5, (res) => res('v')), 50, () => late++), 'v');
  await assert.rejects(withDeadline(after(5, (_, rej) => rej(new Error('denied'))), 50, () => late++), /denied/);
  await after(60, (res) => res());
  assert.equal(late, 0);
});

test('too slow: rejects with timeout, then a late success calls onLate(true, value)', async () => {
  const calls = [];
  await assert.rejects(withDeadline(after(40, (res) => res('v')), 10, (...a) => calls.push(a)), /timeout/);
  await after(50, (res) => res());
  assert.deepEqual(calls, [[true, 'v']]);
});

test('too slow: a late failure calls onLate(false)', async () => {
  const calls = [];
  await assert.rejects(withDeadline(after(40, (_, rej) => rej(new Error('x'))), 10, (...a) => calls.push(a)), /timeout/);
  await after(50, (res) => res());
  assert.deepEqual(calls, [[false]]);
});
```

- [ ] **Step 2: Run, expect FAIL**: `node --test test/deadline.test.mjs` → module not found.
- [ ] **Step 3: Implement `withDeadline`** in `js/lib/deadline.js` (no Firebase import; clears its timer when `work` settles in time).
- [ ] **Step 4: Run, expect PASS**: `node --test test/deadline.test.mjs`.
- [ ] **Step 5: Use it everywhere a save is timed.** Replace the hand-made `Promise.race` timeouts in `save.js` and `changeOrder`, and `inTime` in `settings.js`, with `withDeadline(work, 15_000, onLate)`. Callers still throw or show `NOT_SAVED` on the timeout. Each caller then handles the late result, but only if no newer attempt has started for the same thing. Give each thing a counter: one per menu item id, one for pause, one for timing, one for GCash, one for the open order. Bump it on each attempt and compare it in `onLate`:
  - **Menu switch**, late `ok`: remove the item from `failed` and redraw (the live menu already shows the saved state).
  - **Pause**, late `ok`: clear the card's message. The live store sets the switch.
  - **Timing**, late `ok`: show "Saved".
  - **GCash**, late `ok`: show "GCash details saved", release the chosen picture's URL and set `chosen = null`. Late with the transaction returning `CHOOSE_QR` or another refusal: leave "Not saved".
  - **Order panel**, late `ok` with `moved === false`: clear the message. Late `ok` with `moved === true`: show `ORDER_CHANGED`. Late failure: no change.
- [ ] **Step 6: Run all tests**: `node --test` → all pass.
- [ ] **Step 7: Check by hand (emulator, slow network).** Sign in as an owner on the local emulators. Make the browser's network slow enough that a save takes longer than 15 s: in Chrome or Edge DevTools, under Network → Throttling, add a custom profile with 20000 ms latency. Then:
  - Flip a menu item. After 15 s it shows "Not saved…" and switches back.
  - When the save lands, the error line disappears and the switch shows the new state.
  - Do the same for Save under Timing: "Not saved…" turns into "Saved".

  The scratch harness from the first build (`emu-seed.mjs`, `emu-serve.mjs`, `cdp.mjs` in `C:/Users/Azrael/AppData/Local/Temp/claude/s/108026089875/scratchpad/`) can do this if it still exists. `Network.emulateNetworkConditions` with `latency: 20000` replaces the DevTools profile.
- [ ] **Step 8: Commit** the six files: `git commit -m "Website: a save that lands after Not saved corrects its message" -- <the six paths>` (after `git add` of the two new files).

### Task 3: The large receipt keeps its picture and closes with the panel

**Files:**
- Modify: `Products/js/store/order-panel.js` (`loadReceipt`, `enlarge`, `close`)

**Interfaces:**
- Consumes: nothing new.

- [ ] **Step 1: Keep the receipt as a Blob** (`receiptBlob`) next to `receiptUrl` in `loadReceipt`.
- [ ] **Step 2: Give the large view its own picture URL.** `enlarge()` makes its own object URL from `receiptBlob` and releases it when the large dialog closes. Replacing `receiptUrl` then never blanks it. A new receipt arriving while it is open changes nothing in the large view until it is closed and opened again.
- [ ] **Step 3: Close the large view with the panel.** Keep a reference to the open large dialog. `close()` closes it (which releases its URL) before removing the panel.
- [ ] **Step 4: Run all tests**: `node --test` → all pass.
- [ ] **Step 5: Check by hand (emulator):**
  - Open an order whose payment is `rejected`, then click its receipt to enlarge it.
  - As the customer, send a new receipt: write `files/receipt`, then set `payment.state` to `checking`. The large picture stays visible (`img.naturalWidth > 0`). Closing and reopening it shows the new receipt.
  - Enlarge a receipt, then press Switch store (or Sign out): no dialog stays on screen.
- [ ] **Step 6: Commit**: `git commit -m "Website: the large receipt keeps its picture and closes with the order" -- Products/js/store/order-panel.js`

### Task 4: A store deleted while open stops its screens first

**Files:**
- Modify: `Products/js/store.js` (the store document listener in `openStore`)

**Interfaces:**
- Consumes: `closeStore()` and `loadStores()` (both in `store.js`).

- [ ] **Step 1: Close before reloading.** In `openStore`'s `onSnapshot`, when the store document no longer exists, call `closeStore()` before `localStorage.removeItem(STORE_KEY)` and `loadStores()`. `closeStore()` stops the board (which closes any open order panel), the menu and the settings.
- [ ] **Step 2: Run all tests**: `node --test` → all pass.
- [ ] **Step 3: Check by hand (emulator):**
  - Sign in as an owner of two stores (Drip & Co and Abe's Grill), open Drip & Co and open one of its orders.
  - Delete `stores/drip-and-co` as an admin. The panel closes and the page opens Abe's Grill, the only store left.
  - Add a new `drip-and-co` order: nothing rings, the tab title doesn't count it, and the Abe's Grill board stays empty.
- [ ] **Step 4: Commit**: `git commit -m "Website: a store taken off while open stops its screens" -- Products/js/store.js`

### Task 5: The landing page's owner section describes `/store`

**Files:**
- Modify: `Products/index.html` (the `#owners` section, lines 228–249)
- Test: `Products/test/landing-owners.test.mjs`

**Interfaces:** none.

- [ ] **Step 1: Write the failing test** in `test/landing-owners.test.mjs`. It reads `index.html` and slices from `id="owners"` to the next `</section>`:

```js
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
const owners = html.slice(html.indexOf('id="owners"'), html.indexOf('</section>', html.indexOf('id="owners"')));

test('the owner section talks about running the store, not the staff manager', () => {
  assert.ok(owners.length > 0);
  assert.doesNotMatch(owners, /store manager|live preview|Before you order/i);
  for (const perk of ['Orders on a big screen', 'Check payments at a glance', 'Sold out in one switch', 'Pause when it gets busy']) {
    assert.ok(owners.includes(perk), perk);
  }
  assert.ok(owners.includes('href="/store"'));
});
```

- [ ] **Step 2: Run, expect FAIL**: `node --test test/landing-owners.test.mjs` (finds "store manager").
- [ ] **Step 3: Replace the copy.** Keep the markup and classes and change only the text:
  - HTML comment: `<!-- For store owners: what /store does, with the sold-out switch to try -->`
  - Lead (keep): "Put your menu in front of every QuickServe customer, and keep it right from one page."
  - Four perks (`dt` / `dd`):
    - **Orders on a big screen** / Every order, live, on a laptop or tablet at the counter. A chime tells you when one comes in.
    - **Check payments at a glance** / See the GCash receipt and the amount, then tap Payment received.
    - **Sold out in one switch** / Flip it and the app shows it straight away. Back in stock? Flip it back.
    - **Pause when it gets busy** / Stop new orders for a while, set your preparation time and keep your GCash details up to date.
  - Note under the button: "Use your QuickServe app account. Link it to your store in the app with the invite code from QuickServe."
  - Demo label: "On your Menu tab"
- [ ] **Step 4: Run, expect PASS**: `node --test test/landing-owners.test.mjs`, then all tests: `node --test`.
- [ ] **Step 5: Check by eye**: `node tools/serve.mjs` and open http://localhost:5173/#owners at 1280 px and 390 px. The four perks fit their grid and the demo switch still flips.
- [ ] **Step 6: Commit**: `git commit -m "Landing: the owner section describes the store owner page" -- Products/index.html Products/test/landing-owners.test.mjs` (after `git add` of the test).
