# Order flow, part 2: pay, track, Orders tab, the store's side, store details (M4–M8)

Date: 13 Dec 2026 (revised the same day after checking every claim against the code, the packages and the database docs).

Covers these items from [the app review](../../2026-12-13-app-review.md):
- M4: GCash by hand (D1-A)
- M5, M6
- M7: the store side inside the app (D3-A)
- M8
- MD1: the new bottom bar
- MD3: pickup facts on the store page
- the order rules from M10

Builds on [part 1](2026-12-13-order-flow-m1-m3-design.md).

## Why

Part 1 lets a customer send an order, but then nothing happens: it can't be paid, followed or cancelled, and no store sees it. This round closes the loop. The customer pays by GCash and proves it with the receipt. The store owner, on their own screen in the app, checks the payment, prepares the order and marks it ready and picked up. The customer watches each step live, and finds the store with directions and a call button.

## Goals

- **Store details (M8):**
  - The store manager collects the address, phone and map pin.
  - Store cards and the store page show "Open · closes 9:00 PM" or "Closed · opens 8:00 AM".
  - The store page also shows the address (tap for directions), a call button and "Ready in about 15 min".
- **Pay (M4, by hand):**
  - The owner sets their GCash QR, number and account name in the app.
  - After placing an order, the customer sees the QR and the exact amount, pays in GCash, then uploads the receipt screenshot (the reference number is optional).
  - The owner checks it and taps "Payment received", or "Payment not found" with a reason.
- **Track (M5):**
  - A big pickup code ("C614") and live steps.
  - The pickup time, the address, "Get directions" and "Call store".
  - The customer can cancel until the store confirms payment.
  - Declined or cancelled orders show the store's reason.
- **Orders tab (M6):**
  - Current and past orders. Each opens its tracking screen, which reads as a receipt once the order is done.
  - "Order again" refills the cart, leaving out anything gone or sold out and saying so.
- **Store side (M7):**
  - An owner links their account to their store with an invite code.
  - They get a dedicated store screen with three tabs:
    - **Orders:** new orders ring; check the payment, then Start preparing, Ready and Picked up; decline with a reason; find an order by its pickup code.
    - **Menu:** sold-out switches.
    - **Settings:** GCash and Pause orders.
- **Bottom bar (MD1):** Home · Stores · Orders · Profile. About moves into Profile.
- **Rules (M10, orders part):**
  - Customers see only their own orders, and can change only their payment proof and cancel.
  - Only the store's owners can move an order along. Nobody can mark their own order paid.
  - Tested on the emulator before deploying.

## Non-goals (this round)

- Automatic GCash (D1-B), refunds inside the app (the store refunds by GCash itself), cash at pickup.
- Phone notifications when the app is closed (M9, needs Blaze). New orders ring, and customers see changes, only while the app is open.
- Several staff per store with different roles: every linked owner can do everything for their store.
- Owners editing the store's name, hours, address or menu items in the app. That stays in the store manager. Owners only switch items sold out, set GCash and pause orders.
- "Order again" for past orders from a store that no longer exists. That button just doesn't show.
- Wiping personal details from orders when an account is deleted (rest of M10).

## Anti-goals

- **An order that looks paid when it isn't.** Only the store can set "Payment received", and the store screen always shows the amount it should have received next to the receipt.
- **A customer who can't tell what's happening.** Every state has one plain sentence and, where there is one, one next step.
- **A tap that looks done but isn't.** Firestore normally shows a change on screen at once and sends it later, even with no connection. Here, every change to an order, a receipt or a store waits for the server, inside a transaction with a 15-second limit (as part 1's send does). Either it's saved, or the screen says it isn't.
- **Losing an owner's order because the screen was closed.** Orders live in the database; the store screen shows everything not finished whenever it opens, ring or no ring.
- **Breaking what part 1 built.** The 183 existing tests keep passing. Existing orders (status `sent`, no `payment` field) still read correctly and can still be paid.

## What exists today (what this builds on)

- `orders/{id}` documents with status `sent`, the items, the total, the pickup time, and the customer's name and phone ([order_repository.dart](../../../lib/order/order_repository.dart)). The customer can only create and read their own, one at a time.
- Store hours, prep time and days ahead are already in the store manager and the app ([pickup.dart](../../../lib/order/pickup.dart)).
- The rules already have owners: `members/{storeId}_{uid}`, plus invite codes that an owner claims in one batch (`invites/{code}`). No page makes invites or claims them yet. `canEdit(storeId)` lets owners edit their store's menu and pictures, and `ownerFieldsOnly()` limits which store fields they may change.
- Pictures are stored as bytes in `stores/{id}/images/{imageId}` (no Cloud Storage), at most 600 KiB.
- The store manager ([Products/](../../../Products/)) runs only on this computer, with an admin login. It can't be the owners' tool, which is why the store side lives in the app.
- **The database is the named Enterprise database `default`.** On this edition:
  - Real-time listeners, offline cache and transactions work as on Standard.
  - **No index is created automatically.** A query with no matching index still works, but scans the whole collection, so it gets slower and costs more as orders pile up. This round declares the indexes its queries need (section 7).
- `firebase.json` already configures the `default` database's rules and indexes, and the emulators (Firestore on port 8080). `firestore.indexes.json` is empty today.

## Approaches considered

1. **Owner side in the app, payment by hand, everything in Firestore (chosen).** It matches what you asked for: owners input their QR, customers upload a receipt, owners verify on their own screen. It works without a server. The cost is that rings and live updates only happen while the app is open.
2. **Owner side in the store manager website.** That website would need to go online with a login per store, and browsers ring poorly. Rejected (D3).
3. **Pay before the order is sent** (receipt attached at checkout). The store would only see paid orders. But a customer whose upload fails would be left with a paid order that was never sent, and part 1's "the order is never lost" send would have to change. Rejected: the order is sent first, then paid.

## How it works

### 1. An order's life

Stored on the order:

- `status`: `sent` → `confirmed` → `preparing` → `ready` → `pickedUp`. Or it ends at `declined` (by the store, with `reason`) or `cancelled` (by the customer).
  - `confirmed` means paid and accepted, but not started. An order booked for next Saturday sits there until the store starts it, instead of showing "Preparing" all week.
- `payment`: `{state, ref?, note?}`.
  - `state` is `due` → `checking` (receipt sent) → `received`, or `rejected` (with the store's `note`), after which the customer sends a receipt again.
  - An order from part 1 has no `payment` and reads as `due`.
- `updatedAt` on every change. `createdAt` as in part 1.

Who may change what. Each change is checked by the rules and refused otherwise:

| Who | Change | Allowed when |
|---|---|---|
| Customer | send payment proof: payment → `checking`, with optional `ref` | status `sent`, payment `due` or `rejected`, receipt uploaded |
| Customer | cancel: status → `cancelled` | status `sent` |
| Store | payment received: payment → `received` **and** status → `confirmed` | status `sent`, payment `checking` |
| Store | payment not found: payment → `rejected`, with `note` | status `sent`, payment `checking` |
| Store | start preparing: status → `preparing` | status `confirmed` |
| Store | ready: status → `ready` | status `preparing` |
| Store | picked up: status → `pickedUp` | status `ready` |
| Store | decline: status → `declined`, with `reason` | status `sent`, `confirmed`, `preparing` or `ready` |

Nothing else on an order ever changes: not the items, total, customer, pickup time, store or uid.

The customer's steps read: **Sent · Payment confirmed · Preparing · Ready for pickup · Picked up**. Each is a real status, highlighted while it's the current one. "Accepted" from the review becomes "Payment confirmed", because confirming the payment is when the store takes the order on.

**When two people tap at once** (the customer cancels while the owner taps "Payment received"):
- Each change runs in a transaction that first re-reads the order and checks it is still in the state the person saw.
- Only one wins. The other is told "This order changed before your tap went through. It now shows the latest." and sees the live state.

**Pickup code:** one letter and three digits ("C614"), worked out from the order id, so every phone shows the same code without storing it.
- Letters skip I and O, which read like 1 and 0, leaving 24 letters, so there are 24,000 codes.
- The chance that two of a store's orders on one day share a code is about 1 in 100 at 20 orders a day, and 1 in 20 at 50. With "A27"-style codes (2,600) it would be about 1 in 14 and 1 in 3. The store screen shows the customer's name beside the code, which tells any pair apart.
- The formula: FNV-1a (32-bit) over the id's characters, giving a number h. The letter is `ABCDEFGHJKLMNPQRSTUVWXYZ[h % 24]`, then `(h ÷ 24, rounded down) % 1000` as three digits. For example, "order1" gives C614 and "order2" gives R546.

### 2. Store details (M8)

- **Store manager:** new fields for the address (up to 200 characters), the phone (up to 24) and the map pin.
  - The pin is pasted as "14.5995, 120.9842" (copied from Google Maps), and must be inside the Philippines (latitude 4–22, longitude 116–127).
  - Each field is optional, and the rules already allow all three.
- **Store cards:** under the category, one of:
  - "Open · closes 9:00 PM"
  - "Closed · opens 8:00 AM" (later today)
  - "Closed · opens Tue 10:00 AM" (a later day within the week)
  - "Not taking orders right now" (paused)
  - nothing, when the store has no hours.

  Always Philippine time, whatever the phone's time zone. It refreshes every 30 seconds while on screen.
- **Store page header (MD3):** the same line, plus "Ready in about 15 min" (the store's prep time), the address (tap: opens Google Maps at the pin, or a search for the address when there's no pin) and a "Call" button (only when there's a phone number).
- **Checkout** refuses, in this order:
  - a store with no hours (part 1)
  - a paused store: "{store} isn't taking orders right now."
  - a store without GCash: "{store} hasn't set up GCash yet, so it can't take orders in the app."

  The rules also refuse new orders for a paused store.

### 3. Paying (M4, D1-A)

On the order's screen, while it is `sent` and the payment is `due` or `rejected`, a **Pay** card sits at the top:

- "Pay ₱186 to Drip & Co with GCash". The store's QR is large, with the GCash name and number underneath ("Juan D. · 0917 123 4567").
- **"Save QR to Photos":** a phone can't scan its own screen, so the customer saves the QR, then in GCash taps Pay QR, then Upload QR. **"Copy number"** is there for Send Money instead.
- **"Add receipt":** pick the GCash receipt screenshot from Photos. The optional "Reference number" takes up to 13 digits; spaces typed in are ignored. **"Send proof"** uploads the receipt, then sets the payment to `checking`.
- **While checking:** "Payment sent. Drip & Co is checking it." The receipt thumbnail shows, and the steps stay on "Sent" until the store answers.
- **Rejected:** "Drip & Co couldn't find your payment: {note}. Send the receipt again." The Pay card comes back.
- **Upload fails:** "Not sent. Check your connection and try again." The chosen picture is kept.

**Pictures (receipts and QR codes) are shrunk on the phone:**
- The picture is decoded, its long side cut to at most 1600 pixels, flattened onto white (so a QR with a see-through background doesn't turn black), and saved as JPEG at quality 85, then 70, 55 or 40 until it is at most 614,400 bytes.
- This is done in Dart with the `image` package, not by the photo picker. The picker keeps pictures with see-through parts as PNG, so it can't promise the size.
- If even quality 40 is too big: "That picture is too big. Try a screenshot instead."

Checkout gets one line under the total: "You'll pay with GCash after you place the order." After "Place order", part 1's "Order sent" screen is replaced by the order's tracking screen. Its headline still reads "Order sent to {store}", and the Pay card is right under it.

**Where the receipt is stored:** at `orders/{id}/files/receipt` as bytes, with the same limits as store pictures. Only the customer who owns the order and the store's owners can read it.

**The owner's GCash** (store screen → Settings):
- The QR: pick the store's QR image from Photos. It's shrunk the same way and stored in `stores/{id}/images`; the old QR picture is deleted.
- The GCash number: 11 digits starting with 09.
- The account name as GCash shows it (up to 60 characters).

A store needs all three before it can take orders.

### 4. Tracking (M5)

The order screen (opened after Place order, from Home or from the Orders tab):

- **The headline:**
  - "Order sent to {store}"
  - "{store} confirmed your payment"
  - "{store} is preparing your order"
  - "Ready for pickup at {store}"
  - "Picked up from {store}"
  - "Declined by {store}"
  - "You cancelled this order."
- **The pickup code,** large ("C614"), with "Show this at the counter".
- **The five steps,** with the current one highlighted. They're hidden for a declined or cancelled order.
- **Declined:** the reason in quotes, then "If you paid, {store} will send it back by GCash. Call them if it doesn't arrive."
- **Pickup:** "Pickup: As soon as possible · about 2:45 PM" or "Pickup: Today · 2:30 PM" (part 1's `pickupLabel`).
- **The store:** its name, the address with "Get directions", and "Call store".
- **The items and the total,** as on the old confirmation screen.
- **"Cancel order",** only while it's `sent`. It asks "Cancel this order?" and offers "Keep order" or "Cancel order". If a receipt was already sent, it adds "You've sent a payment. {store} will need to send it back; call them."
- **"Order again",** on a finished order whose store still exists (section 5).
- **"Done",** only when opened right after Place order. It goes back the way the old confirmation screen did.
- **Live:** it follows the order document. A change by the store shows within a second or two while the screen is open. Nothing on it animates forever.
- **Errors:** if the order can't be loaded, "Couldn't load this order. Check your connection." with "Try again".

### 5. Orders tab and Home (M6, MD1, MD4)

- **Bottom bar:** Home · Stores · Orders · Profile (Log In for guests, as today). About moves to a row "About QuickServe" in Profile and a link with the same words at the bottom of the Log In screen. Both open About as its own page.
- **Orders tab, signed in:** the header is "Orders" / "Your current and past orders."
  - **"Current"** lists `sent`, `confirmed`, `preparing` and `ready` orders, soonest pickup first.
  - **"Past"** lists the rest, newest first: the 50 most recent orders, minus the current ones.
  - **Each row** shows "{code} · {store}", "{n} items · ₱186" ("1 item"), the pickup time and a status chip. Tapping a row opens the tracking screen.
  - The pickup time is "2:30 PM" for today, "Tomorrow · 2:30 PM", or "Tue 16 Dec · 2:30 PM".
  - The status chips: "Waiting for payment", "Checking payment", "Payment not found", "Payment confirmed", "Preparing", "Ready for pickup", "Picked up", "Declined", "Cancelled".
  - **Empty:** "No orders yet. Your orders will show here." with "Browse stores".
  - **Load error:** "Couldn't load your orders. Check your connection." with "Try again".
- **Orders tab, guest:** "Log in to see your orders" with "Log in".
- **Order again,** on a finished order's screen:
  1. It loads today's menu (15-second limit). If that fails: "Couldn't load the menu. Check your connection and try again."
  2. It rebuilds each saved item against today's menu: same product, size, choices and add-ons by name, priced today.
  3. An item is left out when the product is gone, it's sold out, its options no longer exist, or the order already holds 50 different items.
  4. If there's an unsent order from another store, it first asks the existing "Start a new order?". If the unsent order is from the same store, the items are added to it.
  5. It opens the order screen with a message:
     - "Added 3 items."
     - or "Added 2 items. Left out: Iced Latte (sold out)." The reasons are "(sold out)", "(no longer on the menu)", "(options changed)" and "(your order is full)".
     - If nothing could be added: "None of these items are available right now." The cart is left as it was.
- **Home, top to bottom:**
  1. A card for each store the person owns: "{store}", "{n} new orders" ("1 new order", "No new orders"; new means status `sent`), and "Open store screen".
  2. A card for each current order, plus any order declined in the last 24 hours: "{code} · {store}" over "{chip} · {pickup time}". Tapping it opens tracking.
  3. The card for the order still being built (part 1).
  4. The stores, as today.

### 6. The store side (M7)

**Linking an owner:**
- In the store manager, a store's page gets **"Invite owner"**.
  - It creates `invites/{code}`: 8 characters from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789`, valid 7 days.
  - It shows the code, a Copy button and the date it stops working.
- In the app: Profile → "Your store" → **"I run a store"** opens a sheet: "Link your store" / "Enter the code QuickServe gave you." / "Store code" / "Link store".
  - The code is checked in one transaction: read the invite, then create the membership and mark the invite used, as the rules' claim already expects. Spaces, dashes and lowercase are fine.
  - Success: "Linked to {store}".
  - Wrong or used code: "That code didn't work. Ask QuickServe for a new one."
  - Expired: "That code has expired. Ask QuickServe for a new one."
  - No connection: "Not linked. Check your connection and try again."
- One account can be both a customer and an owner. The owner can even order from their own store, which is how the phone check works.

**Getting there:** once linked, Profile shows the store's name with "Open store screen", and Home shows the owner card. The store screen is a full page titled with the store's name. Its own bar has **Orders · Menu · Settings**, and the back arrow returns to the customer app.

**Orders tab (the board):**
- **Sections:** **New** (`sent`), **To prepare** (`confirmed`), **Preparing**, **Ready**, each soonest pickup first. Then **Done today** (picked up, declined or cancelled since midnight, Philippine time), latest first.
  - Empty board: "No orders right now. New orders ring while this screen is open."
- **Each card** shows the code, the customer's name, the pickup time, "3 items · ₱186" and a chip. The chips are as in the Orders tab, except a receipt waiting shows "Check payment".
- **The ring:** a short chime plus a vibration when an order appears that wasn't on the first list, or a payment moves to `checking`, while the store screen is open. The Orders tab's badge counts orders with a receipt waiting (`sent` and `checking`).
- **Search:** "Find by pickup code" narrows the board to matching codes.
- **Opening an order:**
  - the customer's name and phone ("Call"), and the pickup time
  - every item with its size, choices, add-ons and note, and the total
  - in a box: "Amount to check in GCash: ₱186", the receipt (tap to enlarge) and "Reference: {ref}" (or "No reference number")
- **The buttons depend on the state:**
  - `sent` + `due`: "Waiting for the customer's payment." and "Decline order".
  - `sent` + `checking`: "Payment received", "Payment not found" (asks "Why couldn't you find the payment?") and "Decline order".
  - `sent` + `rejected`: "Waiting for the customer to send the receipt again." and "Decline order".
  - `confirmed`: "Start preparing" and "Decline order".
  - `preparing`: "Ready for pickup" and "Decline order".
  - `ready`: "Picked up" and "Decline order".
  - Finished orders have no buttons.
- **"Decline order"** asks "Why are you declining?", with quick picks "Sold out", "Too busy", "Store closed" and "Not picked up", or a typed reason.
- **Typed reasons:** 1–120 characters; otherwise "Give a reason (up to 120 characters)". The button is "Send".
- **A failed change** says "Not saved. Check your connection and try again." (or the "This order changed…" message) and nothing moves.

**Menu tab:** every product, grouped by section, with an "Available" switch. It writes `available`, which the rules already let owners change. A failed write says "Not saved…" and the switch flips back.

**Settings tab:**
- **GCash:**
  - The QR preview, or "No QR yet", with "Choose QR picture" ("Change QR picture" once there is one).
  - "GCash number": errors with "Enter the 11-digit GCash number, starting with 09".
  - "Name on GCash": errors with "Enter the name GCash shows (up to 60 characters)".
  - "Save GCash details" shows "GCash details saved" when done. With no QR chosen the first time, it says "Choose your GCash QR picture".
- **Pause orders:** a switch with "New orders are turned away until you switch this off." It's stored as `paused` on the store.

### 7. Rules and indexes

**Rules:**
- **Stores:** two new fields.
  - `paused`: a bool.
  - `gcash`: `{qr: {id, w, h, alt}, number: '09' + 9 digits, name: 1–60 characters}`.
  - Both are added to `validStore` and `ownerFieldsOnly`.
- **Orders, create:** as today, plus:
  - `payment == {state: 'due'}` and `updatedAt == request.time`
  - refused while the store is paused
  - the allowed keys gain `payment` and `updatedAt`; `reason` is only ever set by the store
- **Orders, read:**
  - `get`: the customer, or an owner of the order's store. Part 1's "an id that doesn't exist yet" stays.
  - `list`: only for queries limited to the customer's own uid, or to one store the person owns.
- **Orders, update:**
  - exactly the table in section 1, checked with `diff(...).affectedKeys()` so nothing else changes
  - `updatedAt == request.time` on every change
  - the payment `note` and the decline `reason` 1–120 characters
  - `ref` is 1–13 digits
  - "send proof" also requires the receipt to exist
- **`orders/{id}/files/receipt`** (the only file name allowed):
  - written by the order's customer while the order is `sent` and its payment is `due` or `rejected`
  - read by them or the store's owners
  - same shape as store pictures, at most 614,400 bytes
- **Tests:**
  - On the Firestore emulator, run against a `demo-` project so they can never touch the real one. The emulator needs Java 21, which isn't installed on this computer yet.
  - One test per row of the table, plus the refusals: a customer setting `received`, editing the total, another customer reading or listing the order, a non-owner moving it, a create while paused, an oversized receipt, and the race.
  - Nothing is deployed until they pass.

**Indexes** (in `firestore.indexes.json`, Enterprise format: `"density": "SPARSE_ANY"`, `"multikey": false`), one per query:

| Query | Index |
|---|---|
| Customer's current orders | `orders`: `uid` ↑, `status` ↑ |
| Customer's newest 50 | `orders`: `uid` ↑, `createdAt` ↓ |
| Store's current orders | `orders`: `storeId` ↑, `status` ↑ |
| Store's done today | `orders`: `storeId` ↑, `updatedAt` ↑ |
| Owner's stores | `members`: `uid` ↑ |

Queries work without them (by scanning), so a failed index deploy doesn't stop the app. It only makes these queries slower as data grows.

### 8. Phone features (new packages)

Each package's version was checked against Flutter 3.50.1.

| Package | Version | Used for |
|---|---|---|
| `url_launcher` | 6.3.3 | opening maps and the dialer |
| `image_picker` | 1.2.4 | picking the receipt and the QR from Photos |
| `image` | 4.13.1 | shrinking pictures to JPEG |
| `gal` | 3.0.1 | saving the QR to Photos (Android 7 / API 24 and up, which is Flutter's default minimum) |
| `audioplayers` | 6.8.1 | the chime, a short sound in `assets/sounds/` |

- Vibration uses Flutter's built-in `HapticFeedback`.
- `gal` needs two manifest lines for Android 10 and older: the `WRITE_EXTERNAL_STORAGE` permission with `maxSdkVersion="29"`, and `requestLegacyExternalStorage="true"`.
- All of these sit behind one small `DeviceServices` interface, so widget tests use a fake and never touch the phone.

### 9. One clock

New screens read the time from one `ClockScope`, which ticks every 30 seconds in the app. This is so "Open · closes" changes at closing time, "Done today" rolls over at midnight, and Home drops a declined order after 24 hours. Tests give it a fixed time. Part 1's checkout keeps its own clock.

## Calls I made (check these)

1. **Order first, then pay** (not pay at checkout).
2. **"Payment received" moves the order to "Payment confirmed", and "Start preparing" is a separate tap.** This costs one extra tap on rush orders, but orders booked days ahead don't show "Preparing" all week.
3. **A store needs GCash set up to take orders,** just as it needs hours. Until an owner sets it, no store can take orders in the app.
4. **"Save QR to Photos" and "Copy number"** instead of scanning, because the customer's phone can't scan its own screen.
5. **The reference number is optional**; the screenshot is required.
6. **Owners link with an invite code** from the store manager, and one account can be both owner and customer.
7. **Owners can't edit hours, address or items in the app** this round, only sold-out switches, GCash and Pause.
8. **The pickup code is one letter and three digits ("C614")** instead of the review's "A27" style. With 24,000 codes instead of 2,600, repeats on the same day become rare.
9. **Home shows a declined order for 24 hours,** so the customer notices.
10. **A cancelled or declined order that was already paid is refunded by the store, by hand**; the app says so.
11. **A store can also decline an order that's ready but never collected** ("Not picked up").

## Left to the builder

- The exact layouts, within the brand: `Brand.text`, `Brand` colours, the existing cards and sheets, 48-point tap targets, and `Semantics` labels on icon-only buttons.
- The chime: a 0.4-second two-note tone, made by a small Node script (this computer has no Python) and saved as `assets/sounds/new_order.wav`.
