# Store owners on the website — design

Approved 2026-12-14 (short design: approach and design agreed in conversation).

## Intent

A store owner who has linked their account to a store in the app (Profile → I run a
store → invite code) can sign in on the website and run that store there, with a
dedicated orders screen. The point: take orders on a laptop or tablet at the counter,
on a bigger screen than a phone.

## Goals

- `/store`: a new page, separate from the staff store manager (`/manage`).
- Sign in with the same email and password the owner uses in the app.
- **Orders** (the main screen): live board with New, To prepare, Preparing, Ready,
  Done today; a sound when a new order or a receipt arrives; search by pickup code;
  one order opens large: items, customer, receipt picture (enlargeable), and the
  same next steps as the app: Payment received, Payment not found (with a reason),
  Start preparing, Ready for pickup, Picked up, Decline (with quick reasons).
- **Menu**: each item's available / sold-out switch.
- **Settings**: pause new orders, preparation time (`prepMinutes`, 1–240), days ahead
  (`leadDays`, 0–30), GCash number, name and QR picture.
- An owner with more than one store picks which one to run.
- A "Store owner sign in" link on the landing page.

## Non-goals

- Registering as a store owner on the website. Owners still link with the invite
  code in the app. A signed-in account with no store is told how to link it in the
  app (no code entry on the website).
- Editing the menu itself (names, prices, pictures), store details, or anything
  only QuickServe staff may change. `/manage` stays the staff tool.
- Push notifications when the page is closed.

## Anti-goals

- The page must never load `js/firebase/firebase-config.js` (the staff login); it
  goes online with the other public pages.
- No loosening of `firestore.rules`. Everything an owner does here the rules already
  allow (`isMember(storeId)`), through the same checks as the app.
- It must not disagree with the app: same pickup codes, same status words, same
  order changes, same "still as seen" check before a change.

## Constraints

- Plain HTML + ES modules in `Products/`, Firebase JS SDK 11.10.0 from gstatic, like
  the other pages; `h()` element builder style as in `js/manage.js`.
- Firestore database id `default` (`js/firebase/firebase-public.js`).
- Owner's stores: `members` where `uid == me` (doc id `{storeId}_{uid}`).
- Orders: two live queries merged by id, as the app does: `storeId == s` and
  `status in [sent, confirmed, preparing, ready]`; and `storeId == s` and
  `updatedAt >= Manila midnight`. Indexes already exist.
- Order changes in a transaction that re-reads the order and only writes if its
  status and payment state are unchanged; stamps `updatedAt: serverTimestamp()`.
- Receipt: `orders/{id}/files/receipt` (`data` bytes, `type`).
- GCash QR: a new `stores/{id}/images/{auto}` doc ({data, type, w, h, alt, createdAt},
  ≤ 600 KiB, ≤ 4096 px) plus `gcash: {qr: {id, w, h, alt}, number, name}` in one
  transaction; the old QR image is deleted. Number must match `^09\d{9}$`.
- Browsers only play sound after the page has been clicked once: the board asks
  for a click ("Turn on order sound") if sound is blocked.
- Pickup code: same FNV-1a hash as `lib/order/order_record.dart` (`pickupCode`).

## Approaches

1. **A new owner page, `/store`, using the public Firebase settings (picked).**
   Can go online; reuses the rules' existing owner permissions.
2. Let owners into `/manage`. Rejected: that page carries the staff password and
   only runs on this computer, and its screens edit things owners may not.
3. Build the Flutter app for the web. Rejected: much larger, a second build and
   deploy to maintain, and the website already has its own style and helpers.

## Left to the builder

Layout details, styles (reuse `css/styles.css` tokens), file split under `js/`, and
tests for the pure logic (pickup code, board sections, chip words, change maps,
GCash number check) with `node --test`.
