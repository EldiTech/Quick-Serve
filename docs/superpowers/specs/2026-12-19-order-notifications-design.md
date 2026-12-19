# Order notifications: the store and the customer hear about orders with the app closed

Approved 2026-12-19 (the design was agreed in conversation; the open question,
app only or app and website, was left to Claude: both).

## Intent

Today the store's ring and the customer's live updates only work while the app or
the store page is open. A store can miss an order because the app was closed, and a
customer only learns their food is ready by opening the app. This adds real
notifications, on the lock screen and with the app closed, for both sides:

- **The store** (every owner linked to it) hears about a new order, a receipt to
  check, and a cancellation.
- **The customer** hears when their payment is confirmed or not found, when the
  order is ready, and when it's declined. This makes the "Pickup notifications"
  promise in the feature list true.

It must cost nothing: **Vercel's free (Hobby) plan** and Firebase's free (Spark)
plan. No Blaze.

## Why this works for free

- Firebase Cloud Messaging (the push service) is free on every Firebase plan,
  Spark included.
- What the earlier specs said needed Blaze was Cloud Functions: the small server
  that decides when to send. A Vercel function does that job instead, with the
  Firebase Admin SDK (which works on Spark, as the dropped sign-up server showed).

## Goals

### What the store gets

On every Android phone signed in to the app as one of the store's owners, and every
browser where an owner turned on notifications on `/store`:

| When | Title | Body |
|---|---|---|
| A customer places an order | New order · C614 | Ana S. · 3 items · ₱186 · Pickup 2:30 PM |
| A customer sends a GCash receipt | Check payment · C614 | Ana S. sent a GCash receipt for ₱186 |
| A customer cancels | Order cancelled · C614 | Ana S. cancelled. *(When a receipt had been sent:)* Send their payment back by GCash. |

### What the customer gets

On every Android phone signed in to the app as the order's customer:

| When | Title | Body |
|---|---|---|
| Store confirms the payment | Drip & Co confirmed your payment | C614 · Pickup 2:30 PM |
| Store can't find the payment | Drip & Co couldn't find your payment | "{note}". Send the receipt again. |
| Order is ready | Your order is ready! | Show C614 at the Drip & Co counter. |
| Store declines | Drip & Co declined your order | "{reason}". If you paid, they'll send it back by GCash. |

- **No notification** for Preparing (on most orders it comes a minute after Payment
  confirmed) or Picked up (the customer is at the counter).
- **Pickup time words:** "Pickup 2:30 PM" today, "Pickup tomorrow 2:30 PM",
  "Pickup Tue 16 Dec 2:30 PM", and "Pickup as soon as possible" for ASAP orders.
  Always Philippine time.
- **Customer names** as the order holds them (`customer.name`).

### Behaviour

- **Tapping a notification opens that order:** the customer's tracking screen, or the
  order on the store screen (app) or in the order panel (`/store?order={id}` on the
  website). This also works when the app was closed.
- **One notification per order and side at a time on a phone:** a newer one about the
  same order replaces the older one (Android `tag`), so "Check payment" replaces
  "New order" for C614.
- **Asking permission** (Android 13+ needs it; the website always does):
  - customers: once, right after their first order is placed;
  - owners: when they open the store screen in the app;
  - website: a **Turn on notifications** button on `/store`, next to the existing
    **Turn on order sound**; it hides once on, and says how to unblock it if the
    browser blocked it.
  - If an app user says no, the app doesn't ask again. The store screen shows a quiet
    line "Notifications are off, so new orders only ring while this screen is open."
    with **Turn on** (opens the phone's notification settings for the app).
- **While the app is open:**
  - The store screen keeps its ring; a store notification is not also shown while the
    store screen is on screen.
  - A customer notification is not shown while that order's tracking screen is on
    screen (they can see it change). Anywhere else in the app, it shows as usual.
  - The website shows nothing extra while `/store` is open in a visible tab: it
    already rings.
- **Signing out** stops notifications on that phone or browser. Signing in as someone
  else moves the phone to that account.

## Non-goals

- Notifications for chat messages (the same path could carry them later).
- iPhone. Firebase isn't set up for Apple platforms in the app yet. On the website,
  an iPad or iPhone gets notifications only after **Add to Home Screen**, and the
  site has no web app manifest yet, so that isn't promised this round.
- Notifications to QuickServe staff.
- Choosing which notifications to get, quiet hours, sounds per event.
- A timed backup check for missed notifications (see Approaches).

## Anti-goals

- **A fake or repeated notification.** Nobody can make the server send words they
  chose, to people they chose, or the same step twice. The server reads the order
  itself, decides from its real state what is due, and writes the words.
- **A notification to the wrong person.** Only the order's customer and that store's
  owners get its notifications. A phone address (push token) belongs to one account
  at a time.
- **Phone addresses anyone can read.** They live in a collection only the server can
  reach.
- **A tap that waits on notifications.** Telling the server happens after the save,
  in the background. It never delays a screen, never shows an error, and an order
  change never fails because of it.
- **Secrets in the repo, the app or the website.** The service-account key lives only
  in Vercel's settings and the existing gitignored file on this computer. The
  website's Web Push key (VAPID public key) is public by design.
- **Breaking what exists.** Every app, website and rules test keeps passing. The ring,
  the live board and the chat work exactly as before, with or without notifications
  allowed, and when the Vercel server is down.

## Constraints

- **Firebase Spark:** no Cloud Functions, no database triggers. Firestore, Auth,
  Hosting and Cloud Messaging only.
- **Vercel Hobby:** free, no card. Personal, non-commercial use only: fine while
  QuickServe is built and demoed; a paying business would need Vercel Pro. Functions
  are plenty (1,000,000 calls a month). Hobby timers run too rarely to help here.
- **The database** is the named Enterprise database `default`; it makes no index by
  itself, so new queries declare theirs in `firestore.indexes.json`.
- **The app** is Flutter, Android only for Firebase (`google-services.json` is
  present). **The website** is plain ES modules with Firebase JS SDK 11.10.0 from
  gstatic, on Firebase Hosting (`https://quick-serve-7ec9c.web.app`), and runs
  locally at `http://localhost:5173`.
- **Rule changes** are tested on the emulator (`rules-test/`) before deploying.

## Approaches

1. **The phone that made the change tells the Vercel server (picked).** After an
   order is placed or changed, the app or website calls the server with the order's
   id. The server checks the order and sends what's due. Notifications arrive in a
   second or two, nothing runs when nothing happens, and it needs only Vercel.
   *Limit:* if that phone loses signal in the second after saving, that one
   notification is missed. The order still shows on the other side's screens, as
   today.
2. **The server checks the database on a timer.** It would catch every change even if
   the phone went offline. But Vercel Hobby timers run once a day (a beta page says
   every 15 minutes), far too slow for "new order". A free outside timer service
   could call it every minute, at the cost of a third party, notifications up to a
   minute late, and Firestore reads around the clock.
3. **Firebase Cloud Functions with database triggers.** The cleanest, but needs Blaze.
   Ruled out: nothing paid.

(Another push company, such as OneSignal, was dropped: it still needs a server to
send, and adds a second vendor next to Firebase's free one.)

## How it works

### 1. The Vercel server (`server/`, a new Vercel project)

Node 22, ES modules, no framework, `firebase-admin` only. Deployed from `server/`
with the Vercel CLI. Settings (environment variables, never in the repo):

- `FIREBASE_SERVICE_ACCOUNT`: the service-account JSON, whole.
- `FIRESTORE_DATABASE_ID`: `default`.
- `ALLOWED_ORIGINS`: `https://quick-serve-7ec9c.web.app,https://quick-serve-7ec9c.firebaseapp.com,http://localhost:5173`.

Every call carries the person's Firebase ID token (`Authorization: Bearer …`). The
server checks it with the Admin SDK; without a valid one it answers 401. Browser
calls get CORS headers for `ALLOWED_ORIGINS` only (the app isn't a browser and needs
none).

**`POST /api/devices`** `{token, platform: 'android' | 'web'}`: registers this phone
or browser for the signed-in account. Writes `pushDevices/{sha256(token)}` =
`{uid, token, platform, updatedAt}`, replacing any earlier owner of that token.
Tokens over 4096 characters or an unknown platform: 400.

**`DELETE /api/devices`** `{token}`: unregisters it, only if it belongs to the
caller (otherwise nothing happens; 204 either way). The app and website call it just
before signing out, while the ID token still works.

**`POST /api/notify`** `{orderId}`: sends whatever the order's current state calls
for:

1. Read `orders/{orderId}`. Missing: 200 `{sent: 0}`, nothing sent.
2. Work out the event from the order as stored:

   | Order now | Event | To | Who may ask |
   |---|---|---|---|
   | `sent`, payment `due`, `updatedAt == createdAt` | placed | store | the customer |
   | `sent`, payment `checking` | receipt | store | the customer |
   | `cancelled` | cancelled | store | the customer |
   | `confirmed` | confirmed | customer | a store owner |
   | `sent`, payment `rejected` | rejected | customer | a store owner |
   | `ready` | ready | customer | a store owner |
   | `declined` | declined | customer | a store owner |
   | anything else (`preparing`, `pickedUp`, …) | none | | |

   "Who may ask" is checked (the customer is `order.uid`; an owner has
   `members/{storeId}_{uid}`). Anyone else gets 403. No event: 200 `{sent: 0}`.
3. **Too old:** if `updatedAt` is more than 10 minutes ago, nothing is sent (a late
   retry must not ring a store about an old order).
4. **Once only:** create `pushSent/{orderId}_{event}_{updatedAt in ms}` with
   `create()`, which fails if it exists. If it exists, nothing is sent. Each real
   change has its own `updatedAt`, so a receipt sent again after "payment not found"
   notifies again, but a repeated call never does. (Chat writes don't touch
   `updatedAt`, so they can't fake a new change.)
5. **Who receives:** for the store, every `members` doc with that `storeId`, then
   their `pushDevices`; for the customer, `pushDevices` with `uid == order.uid`.
   No devices: 200 `{sent: 0}`.
6. **Send** with `messaging.sendEachForMulticast`, at most 500 tokens a call:
   - `notification: {title, body}` from the tables above (the words are built on the
     server from the order; text from the order is cut to fit, reasons in quotes).
   - `data: {orderId, storeId, side: 'store' | 'customer', event}`.
   - `android: {priority: 'high', notification: {channelId: 'store_orders' |
     'order_updates', tag: '{orderId}-{side}'}}`.
   - `webpush: {fcmOptions: {link: 'https://quick-serve-7ec9c.web.app/store?order={orderId}'}, notification: {tag: '{orderId}-store', icon: '/img/quickserve_mark.png'}}`.
7. **Dead tokens:** answers `messaging/registration-token-not-registered` or
   `messaging/invalid-registration-token` delete that `pushDevices` doc.
8. Answer 200 `{sent: n}`.

The pickup code uses the same FNV-1a formula as the app and website ("order1" →
C614), copied into the server with the same test.

### 2. The database

- **`pushDevices/{sha256(token)}`** and **`pushSent/{id}`**: server-only. The rules'
  final catch-all already refuses every client; a comment names them, and rules tests
  prove a signed-in user can't read or write either.
- **Indexes:** `pushDevices`: `uid` ↑; `members`: `storeId` ↑ (Enterprise format, as
  the existing ones).
- Nothing on orders changes. No rule on orders changes.

### 3. The app

- **New packages:** `firebase_messaging` (push) and `flutter_local_notifications`
  (the two Android channels, and showing a notification while the app is open).
  Versions that match `firebase_core ^5.2.0` are picked when planning.
- **Channels** (made at start-up):
  - `store_orders` "New orders": high importance, the existing chime
    (`assets/sounds/new_order.wav` copied to `android/app/src/main/res/raw/`),
    vibration.
  - `order_updates` "Order updates": high importance, the phone's normal sound.
- **Manifest:** `POST_NOTIFICATIONS` permission; the default channel and the small
  icon (a white QuickServe mark) for messages that arrive without a channel.
- **A `PushService`** behind an interface, like `DeviceServices`, so widget tests use
  a fake. It:
  - asks permission at the two moments above, remembering a "no" (shared
    preferences) so it never nags;
  - registers the token with `/api/devices` when someone is signed in and
    permission is granted, and again when Firebase refreshes the token;
  - unregisters before sign-out;
  - opens the right screen from a tapped notification (`onMessageOpenedApp`, and
    `getInitialMessage` for a cold start, handled once the app shell is up);
  - shows foreground messages through the local-notifications plugin, except in the
    two cases in Behaviour.
- **Telling the server:** `FirestoreOrderRepository.place` (only when it created the
  order, not when it found an earlier send) and `change` (when it saved) call
  `notify(orderId)` afterwards. It's fire-and-forget: one retry after 3 seconds,
  errors only logged, never awaited by the screen. Sending proof is a `change`, so it
  is covered.
- **The server's address** is one constant (`notifyServerUrl`), set after the first
  Vercel deploy.

### 4. The website (`/store`)

- **`firebase-messaging-sw.js`** at the site root (Products/), using the compat
  scripts of the same SDK version, so the browser can show notifications with the
  page closed. Clicking one opens or focuses `/store?order={id}`.
- **Turn on notifications** button: asks permission, gets the token with the public
  VAPID key (stored in `js/firebase/firebase-public.js`, which is public), registers
  it with `/api/devices` (`platform: 'web'`). Signing out unregisters it.
- **`/store?order={id}`** opens that order's panel if it belongs to the store being
  run (switching store first if the owner runs it too).
- **Telling the server:** after each order change the website saves, the same
  fire-and-forget `notify(orderId)`.
- `firebase.json` hosting keeps serving the new file (it isn't in the ignore list);
  a hosting test checks it.

### 5. Setting it up (steps for the user, done with Claude's help)

1. Make a free Vercel account (sign in with GitHub).
2. Log in the Vercel CLI on this computer and deploy `server/`.
3. Paste the service-account key and the two other settings into the Vercel
   project.
4. In the Firebase console, Cloud Messaging → Web Push certificates → **Generate key
   pair**; the public key goes in the website.
5. Check the "Firebase Cloud Messaging API (V1)" is enabled for the project.
6. Put the server's address in the app, build a new app download, and deploy the
   website.

## Tests

- **Server** (`node --test`): the event table (every row, and who may ask), the
  words for each event (pickup times in Manila time, cut long reasons), the
  pickup code, the "too old" and "once only" rules, dead-token clean-up, token
  ownership on register/unregister, 401/403/400 answers, CORS. Firebase is faked.
- **Rules** (emulator): clients can't read or write `pushDevices` or `pushSent`.
- **App:** the fake push service: permission asked at the right moments and once;
  `place`/`change` call notify only on a real save; a tapped notification opens the
  right screen; foreground suppression on the store screen and on the order's own
  screen.
- **Website:** pure logic (reading `?order=`, the button's states).
- **By hand, end to end:** two phones and a laptop. Place an order with the store's
  app closed; the store's phone and browser ring. Send a receipt; confirm it; mark it
  ready; decline one; cancel one. Each arrives once, opens the right order, and
  nothing arrives for Preparing or Picked up.

## Calls Claude made (check these)

1. **App and website** both get store notifications (the open question).
2. **The order chat** isn't included.
3. **No timed backup**: a missed notification after a signal drop is accepted.
4. **Preparing and Picked up** don't notify.
5. **Ten minutes** is how stale a change can be and still notify.
6. **The store's notifications use the store chime**; the customer's use the phone's
   normal sound.
7. **Owners are asked for permission** when they open the store screen; customers
   after their first order.
8. **The server lives in `server/`** in this repo, like the dropped sign-up server.

## Left to the builder

- Exact layout and wording of the website button and the app's "Notifications are
  off" line, within the brand (`Brand` colours, `css/styles.css` tokens).
- The white notification icon, drawn from `quickserve_mark.png`.
- Package versions, after checking them against the installed Flutter.
