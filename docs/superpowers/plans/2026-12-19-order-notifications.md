# Order Notifications Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The store and the customer get real notifications about orders (lock screen, app or page closed) through a free Vercel server and Firebase's free push service.

**Architecture:** After an order is placed or changed, the app or website calls `POST /api/notify {orderId}` on a Vercel function. The function reads the order with the Firebase Admin SDK, works out from its real state which notification is due, claims it once in a server-only collection, and sends it with Firebase Cloud Messaging to the devices registered for the recipients (`POST /api/devices`). The app uses `firebase_messaging` + `flutter_local_notifications`; the website uses the Firebase JS messaging SDK and a service worker.

**Tech Stack:** Node 22 ES modules + `firebase-admin` on Vercel Hobby; Flutter (`firebase_messaging`, `flutter_local_notifications`, `http`); plain ES modules + Firebase JS SDK 11.10.0 (gstatic); Firestore named database `default`; `node --test`, `flutter test`, the rules emulator.

**Spec:** [docs/superpowers/specs/2026-12-19-order-notifications-design.md](../specs/2026-12-19-order-notifications-design.md)

## Global Constraints

- Nothing paid: Vercel Hobby, Firebase Spark. No Cloud Functions, no Blaze.
- Firestore database id is `default` (not `(default)`): `getFirestore(app, 'default')` on the server.
- The service-account key never enters the repo, the app or the website. On the server it comes only from the env var `FIREBASE_SERVICE_ACCOUNT` (the whole JSON). The local key file stays gitignored and is never printed.
- Env vars: `FIREBASE_SERVICE_ACCOUNT`, `FIRESTORE_DATABASE_ID=default`, `ALLOWED_ORIGINS=https://quick-serve-7ec9c.web.app,https://quick-serve-7ec9c.firebaseapp.com,http://localhost:5173`.
- Telling the server is fire-and-forget: one retry after 3 seconds, errors only logged, never awaited by a screen, never fails an order change.
- No rule on `orders` changes. `pushDevices` and `pushSent` are server-only.
- Words, exactly (Manila time, UTC+8, no daylight saving; `₱` amounts with `en-PH` grouping; "1 item" / "n items" counting each item's `qty`):
  - store: `New order · {code}` / `{name} · {n items} · {₱total} · {pickup}`; `Check payment · {code}` / `{name} sent a GCash receipt for {₱total}`; `Order cancelled · {code}` / `{name} cancelled.` + (when payment had been `checking`, `received` or `rejected`, i.e. a receipt was sent) ` Send their payment back by GCash.`
  - customer: `{store} confirmed your payment` / `{code} · {pickup}`; `{store} couldn't find your payment` / `"{note}". Send the receipt again.`; `Your order is ready!` / `Show {code} at the {store} counter.`; `{store} declined your order` / `"{reason}". If you paid, they'll send it back by GCash.`
  - `{pickup}`: `Pickup as soon as possible` (asap), `Pickup 2:30 PM` (today), `Pickup tomorrow 2:30 PM`, `Pickup Tue 16 Dec 2:30 PM`.
- Android channels: `store_orders` "New orders" (high, the chime `new_order`, vibration) and `order_updates` "Order updates" (high, default sound). Android `tag`: `{orderId}-{side}`.
- Web click link: `https://quick-serve-7ec9c.web.app/store?order={orderId}`.
- All existing app (`flutter test`), website (`node --test Products/test`) and rules tests keep passing.

## Review Focus

1. **A repeated or late `notify` call** (double tap, retry, a phone that comes back online an hour later): nothing is sent twice, nothing older than 10 minutes is sent. Tests in Task 3.
2. **A token that moves between accounts** (owner signs out, a customer signs in on the same phone): the device then gets only the new account's notifications. Tests in Task 2.
3. **An owner who is also the order's customer** (ordering from their own store, the phone check): they get both the store's and the customer's notifications, and the store's isn't suppressed by being the customer. Test in Task 3.
4. **Notifications refused or the server down**: ordering, the board, the ring and the chat behave exactly as before; no error text appears. Tests in Tasks 6 and 9.
5. **Long or odd text from the order** (a 120-character reason, an empty customer name, a missing pickup time): the words still read well; long text is cut with "…" to fit, missing parts are dropped. Tests in Task 1.

---

## File map

```
server/                         new Vercel project (Root Directory = server)
  package.json                  type module, node 22.x, firebase-admin, test script
  .gitignore                    node_modules, .vercel, .env*
  README.md                     what it does, settings, deploy, test
  api/devices.js                POST/DELETE /api/devices (thin: real deps → handler)
  api/notify.js                 POST /api/notify (thin)
  lib/orders.js                 pickupCode, pesos, itemCount, readOrder(id, data)
  lib/words.js                  pickupWords, messageFor
  lib/events.js                 eventFor
  lib/http.js                   cors, bearer, json answer helpers, makeHandler wrapper
  lib/devices.js                registerDevice, unregisterDevice (core)
  lib/notify.js                 notifyOrder (core)
  lib/firebase.js               admin init from env; firestoreStore, fcmSender, adminAuth
  test/*.test.mjs, test/memory.mjs (in-memory store, sender, auth fakes)
firestore.rules, firestore.indexes.json, rules-test/orders.test.mjs (push collections)
lib/notify/notifier.dart        Notifier interface, HttpNotifier, NoNotifier
lib/notify/notifying_orders.dart  OrderRepository decorator
lib/notify/push_service.dart    PushService interface, NoPushService, PushScope, OnScreen
lib/notify/phone_push.dart      PhonePushService (firebase_messaging + local notifications)
lib/notify/push_accounts.dart   AccountRepository decorator (unregister before logOut)
lib/notify/server.dart          notifyServerUrl
test/support/fake_push.dart, test/support/fake_notifier.dart, test/notify_*_test.dart
android/app/src/main/AndroidManifest.xml, res/raw/new_order.wav, res/drawable*/ic_stat_quickserve.png
Products/firebase-messaging-sw.js, Products/js/lib/push.js, Products/js/store/push.js
Products/js/store/order-panel.js, Products/js/store.js, Products/store.html, Products/js/firebase/firebase-public.js
Products/test/push.test.mjs, Products/test/hosting.test.mjs
```

---

### Task 1: Server words and events (pure logic)

**Files:**
- Create: `server/package.json`, `server/.gitignore`, `server/lib/orders.js`, `server/lib/words.js`, `server/lib/events.js`
- Test: `server/test/orders.test.mjs`, `server/test/words.test.mjs`, `server/test/events.test.mjs`

**Interfaces:**
- Produces:
  - `pickupCode(id: string): string` (same FNV-1a as `Products/js/lib/orders.js`), `pesos(n): string`, `itemCount(n): string`.
  - `readOrder(id, data): Order` where `Order = {id, uid, storeId, storeName, customerName, total, itemCount, status, payment: {state, note}, reason, pickup: {asap: bool, atMs: number|null}, createdAtMs, updatedAtMs}`; `data` timestamps are admin `Timestamp`s (`toMillis()`), missing fields default (`payment.state` `'due'`, strings `''`, numbers `0`, `itemCount` = sum of `items[].qty`, ≥ 0).
  - `pickupWords(pickup, nowMs): string`, `messageFor(event, order, nowMs): {title, body}`.
  - `eventFor(order): {event, to: 'store'|'customer', askedBy: 'customer'|'owner'} | null`, with `event` one of `placed`, `receipt`, `cancelled`, `confirmed`, `rejected`, `ready`, `declined`.

- [ ] **Step 1: Scaffold `server/`**

`package.json`: `{"name":"quickserve-notify","private":true,"type":"module","engines":{"node":"22.x"},"scripts":{"test":"node --test test/"},"dependencies":{"firebase-admin":"^13"}}`. `.gitignore`: `node_modules/`, `.vercel/`, `.env*`. Run `npm install` in `server/`; commit `package-lock.json`.

- [ ] **Step 2: Write the failing tests**

```js
// orders.test.mjs
assert.equal(pickupCode('order1'), 'C614'); assert.equal(pickupCode('order2'), 'R546');
assert.equal(pesos(1860), '₱1,860'); assert.equal(itemCount(1), '1 item'); assert.equal(itemCount(3), '3 items');
const o = readOrder('order1', { items: [{ qty: 2 }, { qty: 1 }], customer: { name: 'Ana S.' } });
assert.equal(o.itemCount, 3); assert.equal(o.payment.state, 'due'); assert.equal(o.pickup.atMs, null);

// words.test.mjs — now = Tue 15 Dec 2026 10:00 Manila = Date.UTC(2026, 11, 15, 2, 0)
assert.equal(pickupWords({ asap: true, atMs: null }, now), 'Pickup as soon as possible');
assert.equal(pickupWords({ asap: false, atMs: Date.UTC(2026, 11, 15, 6, 30) }, now), 'Pickup 2:30 PM');
assert.equal(pickupWords({ asap: false, atMs: Date.UTC(2026, 11, 16, 6, 30) }, now), 'Pickup tomorrow 2:30 PM');
assert.equal(pickupWords({ asap: false, atMs: Date.UTC(2026, 11, 22, 6, 30) }, now), 'Pickup Tue 22 Dec 2:30 PM');
assert.equal(pickupWords({ asap: false, atMs: null }, now), '');
// one test per event, exact strings from Global Constraints, with
// order = {id:'order1', storeName:'Drip & Co', customerName:'Ana S.', total:186, itemCount:3, pickup 2:30 PM today}
assert.deepEqual(messageFor('placed', order, now), { title: 'New order · C614', body: 'Ana S. · 3 items · ₱186 · Pickup 2:30 PM' });
assert.deepEqual(messageFor('ready', order, now), { title: 'Your order is ready!', body: 'Show C614 at the Drip & Co counter.' });
// cancelled with payment due vs checking (the GCash sentence only for the latter)
// declined with a 120-character reason: body ≤ 178 characters, reason cut with '…' at 100
// empty customerName: 'New order · C614' body starts with '3 items'; missing pickup: no trailing ' · '

// events.test.mjs — every row of the spec's table, e.g.
assert.deepEqual(eventFor(ord({ status: 'sent', payment: { state: 'due' }, createdAtMs: 5, updatedAtMs: 5 })), { event: 'placed', to: 'store', askedBy: 'customer' });
assert.equal(eventFor(ord({ status: 'sent', payment: { state: 'due' }, createdAtMs: 5, updatedAtMs: 9 })), null);
assert.equal(eventFor(ord({ status: 'preparing' })), null); assert.equal(eventFor(ord({ status: 'pickedUp' })), null);
```

- [ ] **Step 3: Run to see them fail**

Run: `cd server && npm test` — Expected: FAIL, modules not found.

- [ ] **Step 4: Implement `lib/orders.js`, `lib/words.js`, `lib/events.js`**

Manila date parts from `new Date(ms + 8 * 3600e3)` read with `getUTC*`. Text cut: `clip(s, max)` keeps `max - 1` characters plus `…`; customer name clipped at 40, store name at 40, note/reason at 100. Join body parts with ` · `, skipping empty ones.

- [ ] **Step 5: Run the tests** — `cd server && npm test` — Expected: PASS.

- [ ] **Step 6: Commit** — `git add server && git commit -m "Server: the words and events for order notifications"`

---

### Task 2: Server device registration

**Files:**
- Create: `server/lib/http.js`, `server/lib/devices.js`, `server/lib/firebase.js`, `server/api/devices.js`, `server/test/memory.mjs`
- Test: `server/test/devices.test.mjs`, `server/test/http.test.mjs`

**Interfaces:**
- Consumes: nothing from Task 1.
- Produces (used by Task 3):
  - The **store** interface (implemented by `firestoreStore(db)` in `lib/firebase.js` and `memoryStore(seed)` in `test/memory.mjs`):
    `getOrder(id): Promise<Order|null>` (via `readOrder`), `isMember(storeId, uid): Promise<bool>` (doc `members/{storeId}_{uid}`), `memberUids(storeId): Promise<string[]>`, `devicesOf(uids: string[]): Promise<{id, token, platform}[]>` (query `uid in` chunks of 30), `claimSend(key): Promise<bool>` (`create()`; false on ALREADY_EXISTS), `putDevice(id, {uid, token, platform})` (sets `updatedAt` server time), `deviceOwner(id): Promise<string|null>`, `deleteDevice(id)`.
  - **auth**: `verify(idToken): Promise<string /* uid */>` (throws when invalid); `adminAuth()`.
  - `deviceId(token): string` = hex sha256 of the token.
  - `registerDevice({store, uid, token, platform})`, `unregisterDevice({store, uid, token})` (deletes only if `deviceOwner == uid`). Both throw `BadRequest` for a token that is not a non-empty string ≤ 4096 chars, or a platform not `android`/`web`.
  - `makeHandler({methods: {POST?, DELETE?}, getDeps}): (req, res) => Promise<void>` in `lib/http.js`: CORS from `ALLOWED_ORIGINS` (echo the origin only if listed; `OPTIONS` → 204), `Authorization: Bearer` → `deps.auth.verify` (missing/invalid → 401 `{error:'unauthenticated'}`), unknown method → 405, `BadRequest` → 400, `Forbidden` → 403, other errors → 500 (logged). Handler fns get `({deps, uid, body})` and return `{status, json?}`.

- [ ] **Step 1: Write the failing tests**

```js
// devices.test.mjs (memoryStore)
await registerDevice({ store, uid: 'u1', token: 'tokA', platform: 'android' });
assert.equal(await store.deviceOwner(deviceId('tokA')), 'u1');
await registerDevice({ store, uid: 'u2', token: 'tokA', platform: 'android' });     // the phone changes hands
assert.deepEqual((await store.devicesOf(['u1'])).length, 0);
assert.deepEqual((await store.devicesOf(['u2'])).map((d) => d.token), ['tokA']);
await unregisterDevice({ store, uid: 'u1', token: 'tokA' });                         // not theirs: kept
assert.equal(await store.deviceOwner(deviceId('tokA')), 'u2');
await assert.rejects(registerDevice({ store, uid: 'u1', token: 'x'.repeat(4097), platform: 'web' }), BadRequest);
await assert.rejects(registerDevice({ store, uid: 'u1', token: 'tok', platform: 'ios' }), BadRequest);

// http.test.mjs (fake req/res objects)
// no Authorization → 401; bad token → 401; OPTIONS from listed origin → 204 with
// Access-Control-Allow-Origin echoed; unlisted origin → no ACAO header; GET → 405;
// POST /api/devices with a good token → 204 and the device saved.
```

- [ ] **Step 2: Run to see them fail** — `cd server && npm test` — Expected: FAIL.

- [ ] **Step 3: Implement** `lib/http.js`, `lib/devices.js`, `test/memory.mjs`, `lib/firebase.js` (init once: `initializeApp({credential: cert(JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT))})`, `getFirestore(app, process.env.FIRESTORE_DATABASE_ID ?? 'default')`), and `api/devices.js`:

```js
export default makeHandler({
  getDeps: realDeps,                       // {store: firestoreStore(db), auth: adminAuth(), sender: fcmSender()}
  methods: {
    POST: async ({ deps, uid, body }) => { await registerDevice({ store: deps.store, uid, ...pick(body) }); return { status: 204 }; },
    DELETE: async ({ deps, uid, body }) => { await unregisterDevice({ store: deps.store, uid, token: body?.token }); return { status: 204 }; },
  },
});
```

- [ ] **Step 4: Run the tests** — Expected: PASS (and Task 1's still pass).

- [ ] **Step 5: Commit** — `git commit -m "Server: phones and browsers register for notifications"`

---

### Task 3: Server notify

**Files:**
- Create: `server/lib/notify.js`, `server/api/notify.js`
- Modify: `server/lib/firebase.js` (add `fcmSender()`), `server/test/memory.mjs` (add `memorySender`)
- Test: `server/test/notify.test.mjs`

**Interfaces:**
- Consumes: `eventFor`, `messageFor` (Task 1); store, auth, `makeHandler` (Task 2).
- Produces: `notifyOrder({store, sender, uid, orderId, nowMs}): Promise<{sent: number}>`; throws `Forbidden` when `uid` isn't who may ask.
  - **sender**: `send(tokens: string[], message): Promise<{ok: bool, code?: string}[]>`; `fcmSender()` wraps `getMessaging().sendEachForMulticast({tokens, ...message})`, 500 tokens per call.
  - `message = {notification: {title, body}, data: {orderId, storeId, side, event}, android: {priority: 'high', notification: {channelId, tag: '{orderId}-{side}'}}, webpush: {fcmOptions: {link}, notification: {tag: '{orderId}-store', icon: '/img/quickserve_mark.png'}}}`; `channelId` is `store_orders` for side `store`, `order_updates` for `customer`; `webpush` only on store messages.

- [ ] **Step 1: Write the failing tests** (memory store seeded with store `drip-and-co`, owners `own1`, `own2`, customer `cus`, devices for each, now = `Date.UTC(2026, 11, 15, 2, 0)`)

```js
test('a placed order rings every owner device once', ...)       // sent === 2; second call → sent 0; one sender call
test('the customer asking for a store-side event they cannot ask for → Forbidden', ...)  // cus asks 'confirmed'
test('a stranger → Forbidden', ...)
test('older than 10 minutes → nothing', ...)                      // updatedAtMs = now - 10*60e3 - 1
test('a receipt sent again after rejection notifies again', ...)  // new updatedAtMs → new claim key
test('preparing → nothing, no claim written', ...)
test('owner who is also the customer gets the store message', ...) // order.uid = own1, placed → own1's device in tokens
test('dead tokens are removed', ...)  // sender answers {ok:false, code:'messaging/registration-token-not-registered'} → device gone; 'messaging/internal-error' → kept
test('message shape', ...)            // channelId, tag 'order1-store', webpush link 'https://quick-serve-7ec9c.web.app/store?order=order1'; customer message has no webpush
test('missing order → {sent: 0}', ...)
```

Claim key: `${orderId}_${event}_${updatedAtMs}`. Freshness: send only when `nowMs - updatedAtMs <= 600_000`.

- [ ] **Step 2: Run to see them fail** — Expected: FAIL.

- [ ] **Step 3: Implement `lib/notify.js`, `fcmSender()`, `api/notify.js`** (`POST` only: `notifyOrder({...deps, uid, orderId: body?.orderId, nowMs: Date.now()})` → 200 `{sent}`; `orderId` not a non-empty string ≤ 128 chars → `BadRequest`). Order of checks: event → who may ask → freshness → claim → recipients → send → clean-up.

- [ ] **Step 4: Run the tests** — Expected: PASS.

- [ ] **Step 5: Write `server/README.md`** (what each endpoint does, the three settings, `npm test`, deploy steps from Task 5) and commit — `git commit -m "Server: notify the store and the customer about an order"`

---

### Task 4: Database rules and indexes

**Files:**
- Modify: `firestore.rules` (comment above the catch-all), `firestore.indexes.json`, `rules-test/orders.test.mjs`, `rules-test/README.md`

- [ ] **Step 1: Write the failing-or-passing guard tests** in `rules-test/orders.test.mjs`:

```js
test('push collections are server-only', async () => {
  const me = env.authenticatedContext('cus').firestore();
  await assertFails(getDoc(doc(me, 'pushDevices/abc')));
  await assertFails(setDoc(doc(me, 'pushDevices/abc'), { uid: 'cus', token: 't', platform: 'android' }));
  await assertFails(getDocs(query(collection(me, 'pushDevices'), where('uid', '==', 'cus'))));
  await assertFails(setDoc(doc(me, 'pushSent/x'), {}));
});
```

- [ ] **Step 2: Run** (emulator, per `rules-test/README.md`) — Expected: PASS already (the catch-all refuses); this pins it.

- [ ] **Step 3: Add the comment** in `firestore.rules` above `match /{document=**}`: `// pushDevices and pushSent: written and read only by the notification server (Admin SDK); no client may touch them.` Add indexes to `firestore.indexes.json` in the existing Enterprise format: `pushDevices` (`uid` ↑) and `members` (`storeId` ↑). Add a line on push collections to `rules-test/README.md`.

- [ ] **Step 4: Run the rules tests again** — Expected: all PASS.

- [ ] **Step 5: Commit** — `git commit -m "Rules: the notification server's collections stay server-only"`

---

### Task 5: Put the server online (with the user)

Steps the user does are marked **(you)**; Claude prepares commands and checks.

- [ ] **Step 1 (you):** make a free Vercel account at vercel.com (Hobby, sign in with GitHub). No card.
- [ ] **Step 2 (you):** in the Claude prompt type `! npx vercel login` and finish the login in the browser.
- [ ] **Step 3:** from `server/`: `npx vercel link` (new project `quickserve-notify`), then add the settings for Production: `npx vercel env add FIRESTORE_DATABASE_ID production` (`default`), `ALLOWED_ORIGINS` (value from Global Constraints), and `FIREBASE_SERVICE_ACCOUNT` piped from the gitignored key file (`npx vercel env add FIREBASE_SERVICE_ACCOUNT production < ../quick-serve-7ec9c-firebase-adminsdk-*.json`), never echoed.
- [ ] **Step 4:** `npx vercel deploy --prod`. Note the address (e.g. `https://quickserve-notify.vercel.app`).
- [ ] **Step 5: Check it** — `curl -s -o /dev/null -w "%{http_code}" -X POST https://<address>/api/notify` → `401`; with `-H "Origin: https://quick-serve-7ec9c.web.app" -X OPTIONS` → `204` and the ACAO header.
- [ ] **Step 6 (you):** Firebase console → Project settings → Cloud Messaging: confirm "Firebase Cloud Messaging API (V1)" is Enabled; under Web Push certificates press **Generate key pair** and paste the public key to Claude.
- [ ] **Step 7:** deploy indexes: `npx firebase-tools deploy --only firestore:indexes`.

---

### Task 6: App: telling the server after each save

**Files:**
- Create: `lib/notify/server.dart`, `lib/notify/notifier.dart`, `lib/notify/notifying_orders.dart`, `test/support/fake_notifier.dart`
- Modify: `pubspec.yaml` (`http`), `lib/main.dart`
- Test: `test/notify_orders_test.dart`

**Interfaces:**
- Consumes: `/api/notify` (Task 3); `OrderRepository` (`lib/order/order_repository.dart`).
- Produces:
  - `const notifyServerUrl` in `lib/notify/server.dart` (the Task 5 address).
  - `abstract interface class Notifier { void orderChanged(String orderId); }`; `HttpNotifier(Future<String?> Function() idToken, {http.Client? client, Duration retryAfter = const Duration(seconds: 3)})` posts `{"orderId": id}` with `Authorization: Bearer <token>` to `$notifyServerUrl/api/notify`, retries once on failure or a 5xx, never throws, does nothing without a token; `NoNotifier`.
  - `class NotifyingOrderRepository implements OrderRepository` — `NotifyingOrderRepository(OrderRepository inner, Notifier notifier)`; delegates everything; calls `notifier.orderChanged(id)` after `place` returns `null` (it created the order) and after `change` completes without throwing. Not after `uploadReceipt`, `sendMessage` or `markChatRead`.

- [ ] **Step 1: Write the failing tests** (`FakeOrderRepository` + `FakeNotifier` recording ids)

```dart
test('place that creates the order tells the server', ...)        // calls == ['o1']
test('place that finds an earlier send does not', ...)            // inner returns existing map → calls empty
test('change that saves tells the server', ...)
test('change that throws OrderException does not, and rethrows', ...)
test('chat and receipts do not', ...)
test('HttpNotifier retries once then gives up quietly', ...)      // MockClient: 500, 500 → 2 requests, no throw
test('HttpNotifier sends the bearer token and the order id', ...) // body == {"orderId":"o1"}
```

- [ ] **Step 2: Run** — `flutter test test/notify_orders_test.dart` — Expected: FAIL.

- [ ] **Step 3: Implement**; `flutter pub add http`. In `lib/main.dart` `_connect()`, wrap: `NotifyingOrderRepository(FirestoreOrderRepository(), HttpNotifier(() async => FirebaseAuth.instance.currentUser?.getIdToken()))`.

- [ ] **Step 4: Run** — `flutter test` (all) — Expected: PASS.

- [ ] **Step 5: Commit** — `git commit -m "App: tell the notification server after an order is placed or changed"`

---

### Task 7: App: receiving notifications on Android

**Files:**
- Create: `lib/notify/push_service.dart`, `lib/notify/phone_push.dart`, `lib/notify/push_accounts.dart`, `test/support/fake_push.dart`, `android/app/src/main/res/raw/new_order.wav` (copy of `assets/sounds/new_order.wav`), `android/app/src/main/res/drawable/ic_stat_quickserve.png` (+ `drawable-mdpi…xxxhdpi`, white mark on transparent, drawn from `assets/images/quickserve_mark.png` with a scratch Dart `package:image` script; no Python here)
- Modify: `pubspec.yaml`, `android/app/src/main/AndroidManifest.xml`, `lib/main.dart`, `test/support/test_app.dart`
- Test: `test/notify_push_test.dart`

**Interfaces:**
- Consumes: `/api/devices` (Task 2), `notifyServerUrl` (Task 6), `AccountRepository`.
- Produces (used by Task 8):
  - `abstract interface class PushService`:
    - `Future<void> start({required AccountRepository accounts, required void Function(PushTap tap) onTap})` — creates the channels, listens for token refresh and the signed-in user, registers when signed in and permission is granted, delivers taps (`onMessageOpenedApp`, and `getInitialMessage` once).
    - `Future<PushPermission> permission()`; `Future<PushPermission> ask()` (asks once; a "no" is remembered in shared preferences key `push-asked`, and later `ask()` returns the current state without a prompt); `Future<void> openSettings()`.
    - `Future<void> unregister()`.
    - `OnScreen get onScreen` — what the person is looking at.
  - `enum PushPermission { granted, denied, notAsked }`; `class PushTap { orderId, storeId, side /* 'store' | 'customer' */ }`.
  - `class OnScreen extends ChangeNotifier { String? storeId; String? orderId; }` — screens set and clear these.
  - `PushScope` InheritedWidget with `PushScope.of(context)` (defaults to `NoPushService`).
  - `class PushAwareAccounts implements AccountRepository` — `PushAwareAccounts(AccountRepository inner, PushService push)`; `logOut()` awaits `push.unregister()` (errors swallowed) then `inner.logOut()`; `deleteAccount` the same; everything else delegates.
  - Foreground rule inside `PhonePushService` (`onMessage`): skip when `side == 'store' && onScreen.storeId == data.storeId`, or `side == 'customer' && onScreen.orderId == data.orderId`; otherwise show it with `flutter_local_notifications` on its channel with the same `tag`.
  - Foreground rule as a pure function so it can be tested: `bool showInForeground(Map<String, String> data, OnScreen onScreen)`.

- [ ] **Step 1: Write the failing tests**

```dart
test('foreground: store message hidden while that store screen is open', ...)
test('foreground: store message shown while another store or no store screen is open', ...)
test('foreground: customer message hidden only on that order\'s screen', ...)
test('log out unregisters first, and still logs out when unregister fails', ...)  // FakePush.unregister throws
test('PushTap.fromData reads orderId, storeId, side; null for anything else', ...)
```

- [ ] **Step 2: Run** — `flutter test test/notify_push_test.dart` — Expected: FAIL.

- [ ] **Step 3: Add packages** — `flutter pub add firebase_messaging flutter_local_notifications` (let pub pick versions matching `firebase_core`); if `flutter_local_notifications` asks for core library desugaring, enable it in `android/app/build.gradle.kts` as its README says.

- [ ] **Step 4: Manifest** — `<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>`; meta-data `com.google.firebase.messaging.default_notification_channel_id` = `order_updates` and `com.google.firebase.messaging.default_notification_icon` = `@drawable/ic_stat_quickserve`.

- [ ] **Step 5: Implement** `push_service.dart` (interface, `NoPushService`, `OnScreen`, `PushTap`, `PushScope`, `showInForeground`), `phone_push.dart`, `push_accounts.dart`, `fake_push.dart`; add `push` to `QuickServeApp` and `testApp` (default `FakePushService`). Channels exactly as Global Constraints (`store_orders` uses `RawResourceAndroidNotificationSound('new_order')`). Register with `POST $notifyServerUrl/api/devices {token, platform: 'android'}` after sign-in and on `onTokenRefresh`; unregister with `DELETE`. In `main.dart`: `PushAwareAccounts(FirebaseAccountRepository(), push)`, and `FirebaseMessaging.onBackgroundMessage` is not needed (notification messages show by themselves).

- [ ] **Step 6: Run** — `flutter test` and `flutter analyze` — Expected: PASS, no new warnings.

- [ ] **Step 7: Commit** — `git commit -m "App: notifications arrive on the phone, on two channels"`

---

### Task 8: App: asking, opening and staying quiet on screen

**Files:**
- Modify: `lib/shell/app_shell.dart` (start push, handle taps), `lib/main.dart` (navigator key), `lib/order/checkout_screen.dart` (ask after the first order), `lib/store_side/store_side_screen.dart` (ask on open, off line, `OnScreen.storeId`), `lib/orders/order_track_screen.dart` (`OnScreen.orderId`)
- Test: `test/notify_screens_test.dart`

**Interfaces:**
- Consumes: `PushService`, `PushScope`, `OnScreen`, `PushTap`, `PushPermission` (Task 7).

- [ ] **Step 1: Write the failing widget tests** (`testApp(push: fakePush)`)

```dart
testWidgets('placing an order asks for notifications once', ...)          // fakePush.asks == 1 after two orders
testWidgets('opening the store screen asks', ...)
testWidgets('store screen shows the off line when denied, with Turn on', ...)
  // finds 'Notifications are off, so new orders only ring while this screen is open.' and 'Turn on' → openSettings called
testWidgets('no off line when granted', ...)
testWidgets('store screen marks its store on screen, and clears it when left or backgrounded', ...)
testWidgets('order screen marks its order on screen, and clears it when left', ...)
testWidgets('a customer tap opens the order screen', ...)                  // fakePush.tap(PushTap(orderId:'o1', side:'customer')) → OrderTrackScreen
testWidgets('a store tap opens the store order screen', ...)               // → StoreOrderScreen(orderId: 'o1')
testWidgets('everything works with NoPushService (nothing asked, no line)', ...)
```

- [ ] **Step 2: Run** — Expected: FAIL.

- [ ] **Step 3: Implement.** Ask after a successful `place` in `checkout_screen.dart` (not awaited before navigating). The store screen asks in its first frame after opening, and sets `onScreen.storeId` while visible (clear it on `AppLifecycleState.paused`/`hidden`, restore on `resumed`; same for the track screen). The off line sits at the top of the Orders tab, quiet style within `Brand`, 48-point tap target for **Turn on**. Taps push the screen with a `GlobalKey<NavigatorState>` given to `MaterialApp`; a cold-start tap is handled once `AppShell` has built.

- [ ] **Step 4: Run** — `flutter test` — Expected: PASS. Regenerate any golden screens that changed (`flutter test tool/screens_test.dart --update-goldens`) and look at the store screen with the off line.

- [ ] **Step 5: Commit** — `git commit -m "App: ask for notifications at the right moment and open the order from one"`

---

### Task 9: Website: notifications on /store

**Files:**
- Create: `Products/firebase-messaging-sw.js`, `Products/js/lib/push.js`, `Products/js/store/push.js`
- Modify: `Products/js/firebase/firebase-public.js` (`vapidKey`, `notifyServer`), `Products/js/store/order-panel.js`, `Products/js/store.js`, `Products/store.html`, `Products/test/hosting.test.mjs`
- Test: `Products/test/push.test.mjs`

**Interfaces:**
- Consumes: `/api/devices`, `/api/notify` (Tasks 2–3); the VAPID public key (Task 5).
- Produces:
  - `js/lib/push.js` (pure): `orderFromUrl(search: string): string|null` (`?order=` id, 1–128 chars of `[A-Za-z0-9_-]`, else null); `buttonState({supported: bool, permission: 'default'|'granted'|'denied', registered: bool}): 'hidden'|'offer'|'blocked'` (`hidden` when unsupported or granted+registered; `blocked` shows "Notifications are blocked. Allow them for this site in the browser's settings."); `notifyOrder(fetchFn, url, idToken, orderId)` — one retry after 3 s, never throws.
  - `js/store/push.js`: `mountPush(ctx)` → `{stop()}` (the button, permission, `getToken(messaging, {vapidKey, serviceWorkerRegistration})`, `POST /api/devices {platform: 'web'}`), `unregisterPush(ctx)` (`DELETE`, then `deleteToken`).

- [ ] **Step 1: Write the failing tests**

```js
assert.equal(orderFromUrl('?order=abc123'), 'abc123'); assert.equal(orderFromUrl('?order=../x'), null); assert.equal(orderFromUrl(''), null);
assert.equal(buttonState({ supported: false, permission: 'default', registered: false }), 'hidden');
assert.equal(buttonState({ supported: true, permission: 'default', registered: false }), 'offer');
assert.equal(buttonState({ supported: true, permission: 'denied', registered: false }), 'blocked');
assert.equal(buttonState({ supported: true, permission: 'granted', registered: false }), 'offer'); // re-register
// notifyOrder: fetch rejects twice → resolves, 2 calls; body {"orderId":"o1"}, header 'Authorization: Bearer t'
// hosting.test.mjs: 'firebase-messaging-sw.js is served' — exists and is not left out by firebase.json
```

- [ ] **Step 2: Run** — `node --test Products/test` — Expected: the new tests FAIL.

- [ ] **Step 3: Implement.**
  - `firebase-messaging-sw.js`: `importScripts` the 11.10.0 `firebase-app-compat.js` and `firebase-messaging-compat.js` from gstatic, `firebase.initializeApp(<same public config, inlined>)`, `firebase.messaging()`; a `notificationclick` handler that focuses an open `/store` tab and posts `{orderId}` to it, or opens the notification's link.
  - `store.html`: a **Turn on notifications** button next to **Turn on order sound**, hidden by default.
  - `store.js`: `mountPush(ctx)` with the other screens once a store is shown; the sign-out buttons call `await unregisterPush(ctx)` before `signOut(auth)`; on load and on the worker's message, `openOrder(id, ctx)` if the order belongs to the store being run (read it; if it belongs to another of the owner's stores, switch first; otherwise ignore).
  - `order-panel.js`: where the panel calls `changeOrder(...)` (it has `ctx`), once that call resolves (it throws on "not saved" and "order changed", so those skip it), start `ctx.auth.currentUser.getIdToken().then((t) => notifyOrder(fetch, notifyServer, t, order.id))` without awaiting it, with errors only logged. `changeOrder` itself stays unchanged.
  - Foreground: `onMessage` does nothing (the page rings already).

- [ ] **Step 4: Run** — `node --test Products/test` — Expected: all PASS. Then open `http://localhost:5173/store` (`node Products/tools/serve.mjs`), sign in as an owner, press the button, allow, and check a `pushDevices` doc appears for that uid (read with the scratchpad Node + Admin SDK, as in the memory notes).

- [ ] **Step 5: Commit** — `git commit -m "Website: store owners get order notifications with the page closed"`

---

### Task 10: Release and check end to end

- [ ] **Step 1:** Set `notifyServerUrl` (if not done), `flutter build apk --release`, `node Products/tools/publish-apk.mjs`, commit `Products/downloads` (`git commit -m "Download: new app build with order notifications"`).
- [ ] **Step 2:** `npx firebase-tools deploy --only hosting,firestore:rules,firestore:indexes`.
- [ ] **Step 3: By hand, two phones and a laptop** (store owner on phone A and the laptop at `https://quick-serve-7ec9c.web.app/store`, customer on phone B, store app closed, `/store` tab closed):
  - place an order → phone A and the laptop show **New order · Cxxx** with the chime; tapping opens it;
  - send a receipt → **Check payment** replaces it on phone A;
  - Payment not found → phone B gets the note; send again → store notified again;
  - Payment received → phone B **… confirmed your payment**; Start preparing → nothing; Ready → **Your order is ready!**; Picked up → nothing;
  - a second order declined → phone B gets the reason; a third cancelled after a receipt → store gets the GCash sentence;
  - with phone A's store screen open: it rings, no notification on top; with phone B on that order's screen: no notification;
  - phone A signs out → no more store notifications there;
  - airplane mode on the server-calling phone right after a tap → the order still updates on the other side when opened (the accepted limit).
- [ ] **Step 4:** Update `Products/README.md` (Notifications section: what owners get, the button, the iPad note) and the spec's "Calls" if anything changed; commit.
- [ ] **Step 5:** Run every suite once more: `cd server && npm test`, `flutter test`, `node --test Products/test`, the rules tests. All pass.
