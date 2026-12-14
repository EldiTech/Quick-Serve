# Order flow, part 1: customize, your order, checkout (M1–M3)

Date: 13 Dec 2026. Covers M1, M2 and M3 of [the app review](../../2026-12-13-app-review.md), plus the part of M8 that checkout needs (opening hours, prep time, days ahead).

## Why

Today people can browse menus but can't order anything. This is the first slice of the order flow: a customer builds an order at one shop and sends it with a pickup time. Payment (M4), tracking (M5) and the store's side (M7) come next and build on what this slice saves.

## Goals

- Tap a product, choose its options, add it to an order.
- Keep one order in progress, from one shop, that survives closing the app, and show it wherever the shop appears ("You have an order from this shop").
- Check out with a pickup time the shop can actually meet, and save the order as **Sent**.

## Non-goals (this round)

- Payment (M4). Tracking, cancelling, the Orders tab (M5, M6). The store receiving orders (M7). Notifications (M9).
- The continuous menu with pinned section chips (MD2). The store page keeps its pages of 10.
- Showing hours, address or "Open now" on store cards and the store page (rest of M8, MD3). Only checkout uses the hours this round.

## Anti-goals

- Offering a pickup time the shop is closed at, or sooner than its notice allows.
- Sending the same order twice, or sending an order later, by itself, after the customer gave up (an order that arrives hours late with a stale pickup time is worse than none).
- Losing the order someone built because they had to log in or lost signal.
- Charging a total the customer didn't see. Checkout always prices from the live menu.

## What exists today (what this builds on)

- **Products** (`stores/{id}/menu`) have `price` (the lowest), `available`, and `optionGroups`. Only a group named `Size` is used, `{name: 'Size', min: 1, max: 1, options: [{name, price}]}`, where each option's price is the **full** price of that size. The rules allow up to 8 groups.
- **Add-ons** are one list per store: `addons: [{group, name, price}]`, not linked to products.
- **Food / Beverages:** a store with two or more `categories` files each menu section and add-on group under one of them in `sectionCategories`. Unfiled names belong to both.
- **Live data (13 Dec):** Drip & Co is the only store with drinks (Food + Beverages). Its add-on groups Coffee, Drizzle, Syrup, Sinkers and Toppings are filed under Beverages, and Food extras under Food. UnliChix (Food) has one add-on, "Additional bilao", in a group named "Wings Barkada", which is also a section name. The other four stores have no add-ons.
- **Store manager** (`Products/app.js`): the product form only knows two sizes, Medium and Large. Opening and saving a product with other sizes (Papa Chef's "Solo/Sharing", UnliChix's five wing sizes) would replace them with Medium/Large. This round fixes that.
- **Nothing is saved on the phone** between launches. **No `orders`** in the database or the rules. Profiles hold `name` and `phone`.
- The store rules already accept `hours` (a map keyed `mon`…`sun`); `prepMinutes` and `leadDays` are new.

## Approaches considered

1. **Up to a saved order (chosen).** Build M1–M3, add the hours, prep time and days ahead that checkout needs, and save the order as Sent with rules so only its owner can read it. Payment slots in next.
   This gives real pickup times and a real saved order to build M4, M5 and M7 on.
2. **Stop at the summary.** "Place order" waits for M4 and M7. This is smaller, but the pickup times would be guesses until M8 is done, and nothing is saved to build on.
3. **Keep the order in the database instead of on the phone.** It would follow the person between phones, but it needs login before the first item. That goes against "anyone can browse, log in at Place order" (D4). Rejected.

## How it works

### 1. Drinks and food: which options an item gets

The product sheet takes its shape from the item. A drink gets its add-ons and choices like Sugar and Ice. Food gets none unless the store has set some up for it.

**An item's kind:** the category its section is filed under. If the section is unfiled, the store's only category, when it has exactly one. Otherwise the kind is unknown.

**An add-on group shows on an item when**, checked in this order:
1. The group has the same name as a menu section: it shows only on that section's items. (UnliChix's "Additional bilao" shows only on Wings Barkada.)
2. The group is filed under a category: it shows on items of that kind. (Drip & Co: Sinkers on drinks, Food extras on food.)
3. The group is unfiled: it shows on items that aren't Food. (A Food-only store's stray add-ons stay off its food, per "food has no add-ons".)

**Choice groups** (Sugar, Ice, flavour…) belong to the product itself, in `optionGroups`, so they show only where the store put them.

### 2. Product sheet (M1)

Tapping a product card opens a sheet. It replaces the "View" sheet; what's inside a package now shows in the sheet's description.

```
┌───────────────────────────┐
│ [ big photo ]             │
│ Iced Latte                │
│ Premium Coffee            │
│ description / what's in it│
│ Size *    ○ Medium  ₱89   │   required when there are sizes
│           ● Large   ₱98   │
│ Sugar     ○0% ●50% ○100%  │   choice groups, in stored order
│ Ice       ○Less ●Regular  │
│ Add-ons   □ Pearls  +₱10  │   grouped by add-on group
│           □ Salty cream +₱15
│ Note to the store         │   optional, 120 characters
│ [ less ice           ]    │
│   −  1  +                 │   1 to 20
│ [ Add to order · ₱98 ]    │   live total = (size + choices + add-ons) × qty
└───────────────────────────┘
```

- **Required groups** (Size, or any group with `min: 1`): until one is picked, the button reads "Choose a size" and does nothing. Single-choice groups with a `default` option start on it. Other groups start empty.
- **Sold out:** the sheet still opens to read, and the button is a disabled "Sold out".
- **Unit price:** the chosen size's price, or the product price if it has no sizes, plus the extra on every chosen option and add-on.
- **Editing:** the same sheet, opened from the order screen with the line's choices filled in, saying "Update item · ₱…".
- **Another shop:** if the order in progress is from another shop, tapping the button asks first (see 3).

**Choice group shape** (in `optionGroups`, alongside Size):
`{name: 'Sugar', min: 0|1, max: 1|N, options: [{name: '50%', price: 0, default?: true}]}`. `max: 1` means pick one, a larger `max` means pick up to that many, and `price` is the extra on top. Size stays the special group whose option price is the full price.

### 3. Your order (M2)

- **One order, one shop.** It's saved on the phone (new package: `shared_preferences`), as JSON: the shop, and for each line the product id and name, the chosen size/choices/add-ons with names and prices, the note, the quantity and the unit price. It survives closing the app.
- **Another shop:** adding an item from a different shop asks:
  > **Start a new order?** You have an order from Papa Chef's. Starting one from Drip & Co removes it.
  > [Keep Papa Chef's order] [Start new order]
- **"You have an order from this shop"** shows in three places while an order is in progress:
  - **Store page:** a bar pinned to the bottom, "2 items · ₱186 · View order".
  - **Store card and tile** (Stores tab, Home row): a small "Your order · 2" badge.
  - **Home, at the top:** a card, "You have an order from Papa Chef's · 2 items · ₱186", with a button that opens the store page. It disappears when the order is placed or emptied.
- **Order screen:** each line shows its name, its choices in one line ("Large · 50% sugar · Pearls · "less ice""), its price, and − qty +. Tap a line to edit it in the sheet, and swipe or tap the bin to remove it. Then come the total and a "Checkout" button. Removing the last line empties the order.
- **Prices drift:** the order screen and checkout re-price every line from the live menu. A line whose product is gone or sold out is greyed out with "Sold out" or "No longer on the menu" and is left out of the total. Checkout can't go ahead while such lines are in the order; the screen offers "Remove sold-out items". If a price went up or down, the new price shows, with a one-line note "Prices updated".

### 4. Checkout (M3)

```
┌───────────────────────────┐
│ Checkout · Papa Chef's    │
│ Pickup                    │
│ ● As soon as possible     │   only when the shop is open now and
│   about 15 min            │   needs no notice
│ ○ Choose a time           │
│   [Tue 16 Dec ▾][2:30 PM ▾]│
│ Your details              │
│ Name   [Juan Dela Cruz ]  │   from the profile, editable
│ Phone  [0917 123 4567  ]  │   required
│ ☐ I've read the store's   │   only when the shop has terms
│   terms  (shows them)     │
│ Summary: lines + total    │
│ [ Place order · ₱186 ]    │
└───────────────────────────┘
```

**Pickup times (all Philippine time, UTC+8, no daylight saving):**
- **As soon as possible:** offered only when the shop is open now, has `leadDays` 0, and won't close within `prepMinutes`. It reads "about N min", where N is `prepMinutes` (default 15).
- **Choose a time:** days from today + `leadDays` up to 7 days after that. On each day, slots every 15 minutes from opening + `prepMinutes` (and no sooner than now + `prepMinutes`) to 30 minutes before closing. Days with no slots aren't listed.
- **No hours set:** the shop can't take orders yet. Checkout says "Papa Chef's hasn't set its pickup hours yet, so it can't take orders in the app." and "Place order" is off. All six stores get hours from the store manager before release.
- **Terms:** for a shop with a `pickupNote`, a tick box that "Place order" needs. The terms themselves show above it.

**Logging in:** "Place order" while logged out opens the existing Log in screen (and its Sign up link). Back at checkout, name and phone fill in from the profile and the order is untouched. An unconfirmed email doesn't block ordering.

**Placing the order:**
- The order gets its id when checkout opens, and the id is saved with the order on the phone. A double tap, a retry or a second attempt after a crash all use the same id, so the store can never get two copies.
- The send happens only while online. It's a transaction: if `orders/{id}` exists, it's already sent; otherwise it's created. It is **not** a plain write, which Firestore would queue and send later, by itself.
- While sending, the button shows a spinner and ignores taps.
- **Offline or failed:** "Not sent yet. Your order is saved. Check your connection and try again." with Try again. Nothing is cleared.
- **Sent:** the order on the phone is cleared. A confirmation screen shows "Order sent to Papa Chef's", the pickup time, the items and the total, with "Done" (back to the store). The Home card goes away. Tracking the order is M5.

**The order document** `orders/{id}`:

```
uid, storeId, storeName,
customer: {name, phone},
items: [{productId, name, qty, unitPrice, lineTotal, note,
         size: {name, price} | null,
         choices: [{group, name, price}],
         addons:  [{group, name, price}]}],
total,                     // whole pesos
pickup: {asap: bool, at: timestamp},   // at = the estimate for ASAP
termsAccepted: bool,
status: 'sent',
createdAt: server time
```

Names and prices are copied in, so the order reads the same if the menu changes later.

**Rules (the minimum now; M10 completes them):**
- **Create:** signed in, `uid` is the caller, `status == 'sent'`, the store exists, only the keys above, `items` is a list of 1–50, and `total` is a whole number of at most ₱1,000,000.
- **Read:** only its owner. The rule must also allow reading an id that doesn't exist yet (`resource == null`), or the send's "already sent?" check is refused. No update or delete yet; cancelling comes with M5.
- Rules can't check prices without a server. The store sees the total before preparing (M7), which catches a faked price.

### 5. Store manager (Products/)

- **Store form:**
  - a weekly hours editor: per day, closed or open–close, with one "copy Monday to every day" button. Saved as `hours: {mon: {open: '08:00', close: '21:00'}, …}`, where a missing day means closed.
  - "Usual prep time" in minutes (`prepMinutes`, default 15).
  - "Order at least __ days ahead" (`leadDays`, default 0). West Side's "1–3 days" becomes `leadDays: 1` or more, the store's choice.
- **Product form:**
  - **Sizes** becomes a list of any number of options (name + price), so Papa Chef's and UnliChix sizes survive editing.
  - **Choice groups:** "Add choice group" with a name, "Customer must pick one" / "Pick one, optional" / "Pick up to __", the options (name, extra price) and a default.
  - **Apply to a section:** a "Copy these choice groups to every product in this section" button, so Drip & Co doesn't set Sugar and Ice 50 times.
- The live preview shows the new pieces.

## Calls I made (check these)

- The add-on rule in section 1, including "an add-on group named like a section shows only on that section" (from UnliChix's data).
- A shop with no hours set can't take orders yet (rather than guessing hours).
- Pickup is offered up to 7 days ahead, in 15-minute slots, with the last slot 30 minutes before closing.
- One time range per day, closing after it opens. Split hours (a lunch break) and past-midnight closing can come later.
- Note to the store: 120 characters. Quantity: 1–20 per line.
- Name and phone at checkout aren't saved back to the profile.
- The product sheet replaces the "View" sheet.
- "You have an order from this shop" means the order still being built. Once it's sent, the reminder for a sent order comes with tracking (M5), because nothing can move a Sent order along until the store's side (M7) exists.

## Left to the builder

- Widget structure, file layout, state management. Follow the app's existing pattern: an `InheritedWidget` scope like `StoreScope` and `AccountScope`, with a fake for tests.
- Exact styling, within the brand (`Brand`, the existing cards and sheets).
- Tests:
  - unit tests for pricing, the add-on rule, pickup slots (including around midnight and on closed days) and the saved-order JSON
  - widget tests for the sheet, the order bar, "Start a new order?" and checkout
  - node tests for the store manager's new form logic
  
  Rule tests need the Firestore emulator, which needs Java, and Java isn't installed. Until then, check the rules by hand after deploying.
- **Deploying the rules** (`firebase deploy --only firestore`) goes live, so ask first.
- Update the three speed tests that look for "Order now" if they break (F4).
