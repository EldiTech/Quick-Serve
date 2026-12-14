# QuickServe app: review and feature list

Checked on 13 Dec 2026: every screen, the code, the database rules and the store manager.
**To approve:** tick the boxes, or reply with the numbers (see the end).

Sizes are rough effort: **S** small, **M** medium, **L** large.

## In one minute

- **What works today:** people can browse stores and menus, search and filter a menu, and create and manage an account. It looks polished and consistent, and the code is healthy (no analyzer warnings, all 88 tests pass).
- **What's missing:** the ordering itself. Nobody can add something to an order, pay, or follow an order. Five of the six app features in your brief ([Quickserve.md](../Quickserve.md)) aren't built yet, and the sixth (customizing) is only half there.
- **What I suggest:** build the whole order flow first (choose, cart, checkout, pay, track, pick up), together with the store's side that receives the orders. Everything else waits until that works.
- **Four decisions from you** change how it gets built (section 3).

## 1. Your brief vs. the app today

| Feature in your brief | Today |
|---|---|
| Online ordering | **Not yet.** Menus can be browsed, but nothing can be added to an order |
| Food and drink customization | **Partly.** Sizes and add-ons are shown with prices, but can't be chosen |
| Cashless payment (GCash) | **Not yet** |
| Real-time order tracking | **Not yet** |
| Pickup scheduler | **Not yet.** Stores' opening hours aren't saved anywhere yet either |
| Pickup notifications | **Not yet** |

**The app already promises things it can't do yet:**

- Home and Log in say "Log in for faster checkout" and "Save your orders and favourite stores". There's no checkout, no saved orders and no favourites.
- The welcome screen after sign-up has a "Start ordering" button.
- About says "Order ahead and spend less time waiting".
- Home's "Popular stores" are just the first five stores in the order you set, not the most popular.

Note: the website features in your brief aren't covered here. The `website/` folder from the Dec 7 website work isn't in this project folder any more.

## 2. What's already good (keep it)

- One consistent look taken from the logo: the colours, the Nunito font, the member ticket, the smooth start-up.
- Careful details: big tap targets, labels for screen readers, and it copes with large text and the phone's "reduce motion" setting.
- A strong menu page: search, section chips, "Available only", sold-out badges, the "Before you order" box, the "View" sheet for packages, the Food | Beverages filter.
- Complete accounts: sign up, log in, forgot password, email confirmation, edit name and phone, change password, delete account.

## 3. Decisions I need from you

These change what gets built, so they come first.

### D1. How customers pay with GCash

- **A. GCash by hand.** Checkout shows the store's GCash QR code and the exact amount. The customer pays in their GCash app, then types the reference number (and can attach the receipt screenshot). The store checks its GCash and taps "Payment received" before preparing.
  Works on the free Firebase plan, with no sign-up at a payment company. The store has to check each payment.
- **B. Automatic GCash checkout** through a payment company (for example PayMongo or Xendit). The app opens GCash and the order is marked paid by itself.
  Smoothest for everyone, but it needs a registered business account with the payment company, a fee per payment, and a small server that receives the "payment went through" message. That means switching to Blaze (D2), or an outside server like the Vercel one you set aside.
- **My pick: A now**, built so B can replace it later without redoing checkout.

### D2. Stay on Firebase's free plan, or switch to Blaze?

Blaze is Firebase's pay-as-you-go plan. It keeps the free monthly allowance but needs a card on file. Your project was on the free plan as of Dec 7 (from the website notes).

- **Free plan:** the "your order is ready" alert works only while the app is open, and payments can't be automatic.
- **Blaze:** real notifications even when the phone is locked or the app is closed, and option B for payments.
- **My pick: stay free while building the order flow, and switch to Blaze when we add notifications**, with a budget alert so there are no surprise charges.

### D3. Where do stores receive and handle orders?

Orders need somewhere to land. Today the store manager page ([Products/](../Products/)) runs only on your computer, with one admin login.

- **A. A store side inside this app.** Store staff log in with their store account and see an Orders board instead of the customer tabs. Their phone rings and vibrates when an order comes in.
- **B. An Orders page in the store manager website.** It would have to go online and get a login for each store, and browsers are weaker at ringing for new orders.
- **My pick: A.** One app to build and test, the counter phone can ring, and nothing extra to put online. The store manager stays your admin tool for setting up stores and menus.

### D4. Must people log in to order?

- **My pick: anyone can browse; logging in is asked at "Place order"**, and the order they built is kept. The store needs a name and phone number to match the order, and the customer needs the order saved to track it. An unconfirmed email doesn't block ordering.

## 4. Must-have

### Functions: the order flow

- [ ] **M1. Product sheet: customize and add** (M)
  Tapping a product opens a sheet: a bigger photo, the description, Size (must choose one when there are sizes), the store's add-ons that fit it, a note to the store ("less ice"), quantity, and a button with the live total, "Add to order · ₱98". Sold-out items say "Sold out" and can't be added.
  The store manager also gets a way to add other choices such as Sugar level or Ice (the database already allows them; today only Size is used).
- [ ] **M2. Your order (the cart)** (M)
  After the first item, a bar stays at the bottom of the store page: "2 items · ₱186 · View order". The order screen lists each item with its choices, and you can change the quantity, edit or remove it. One store per order: adding from another store asks "Start a new order?". The order survives closing the app.
- [ ] **M3. Checkout with pickup time** (M)
  Pickup "As soon as possible (about 15 min)" or a chosen time. Only times when the store is open are offered, and stores that need notice (like West Side's 1–3 days) only offer days far enough ahead. Name and phone are filled in from the profile. A tick box for the store's "Before you order" terms when it has some. Then payment, the summary and "Place order".
  A double tap can't send the order twice. If the internet drops, the order isn't lost and the screen says what happened.
- [ ] **M4. Pay with GCash** (M for D1-A, L for D1-B)
- [ ] **M5. Track your order** (M)
  After ordering: a big pickup code (like "A27") and live steps: Sent, Accepted, Preparing, Ready for pickup, Picked up. Or Declined/Cancelled, with the store's reason. It shows the pickup time, the store's address with "Get directions", and "Call store". The customer can cancel until the store accepts. Home shows the current order at the top until it's picked up.
- [ ] **M6. Orders tab** (S)
  Current and past orders. Open one to see its receipt. "Order again" refills the cart, skipping anything sold out and saying so.
- [ ] **M7. Store side: receive and run orders** (L, see D3)
  New orders ring. Accept, or decline with a reason. "Payment received". Then Preparing, Ready, Picked up. Find an order by its pickup code. A "Pause orders" switch for rush hour. Mark items sold out. You link a store owner's account to their store from the store manager.
- [ ] **M8. Store details for pickup** (M)
  The store manager collects opening hours, address and map pin, phone, usual prep time, "order at least X days ahead" (optional), and the store's GCash QR (for D1-A).
  The app shows "Open · closes 9:00 PM" or "Closed · opens 8:00 AM" on store cards and the store page, the address (tap for directions) and a call button. A closed store can still be browsed, and takes orders only for later. All times are Philippine time.
- [ ] **M9. "Your order is ready" alert** (S inside the app; M as a real phone notification, see D2)
- [ ] **M10. Keep orders safe** (M, behind the scenes)
  Database rules so that customers see only their own orders, only that store's staff can move an order along, nobody can mark their own order as paid, and cancelling stops once the store accepts. These get tests (the old rule tests left with the `website/` folder).
  Without a server, the app can't fully stop someone from faking a lower price, so the store always sees the total and the payment before preparing, which catches it.
  If someone deletes their account, the store keeps its order records without their personal details.
- [ ] **M11. Make the wording true** (S)
  Fix the promises listed in section 1 now, or keep them and release M1 to M6 together so they become true. "Favourite stores" stays untrue unless you approve G1. Rename "Popular stores" to "Stores" (or "Featured") until there are real order counts.
- [ ] **M12. Privacy policy and terms, before real customers** (S)
  You'll hold names, emails, phone numbers and payment details, so the Philippine Data Privacy Act applies, and app stores ask for a privacy policy link. Link both from sign-up and Profile, plus a Help/contact row.

### Design

- [ ] **MD1. Bottom bar: Home · Stores · Orders · Profile** (S)
  "About app" moves inside Profile, with Help, Privacy, Terms and Version. After ordering, people check their order again and again; About gets read once.
- [ ] **MD2. The store page becomes the ordering page** (M)
  An add button on each product card (opens M1), and the "View order" bar at the bottom.
  One continuous menu, with the section chips pinned at the top that jump to each section, instead of pages of 10. With an order in progress, people scroll back and forth to add things, and pages make them flip back and forth.
  Food | Beverages stays the main filter. Once add-ons are chosen inside each product, the Add-ons tab can go, or stay as a price list: your call.
- [ ] **MD3. Pickup facts at the top of the store page** (S)
  Open or closed and the hours, the address, and "Ready in about 15 min", beside the logo. The "Before you order" box stays.
- [ ] **MD4. Home earns its place** (S)
  The current order card on top (when there is one), then "Order again" with your last few orders, then the stores.
- [ ] **MD5. Every ordering hiccup gets a plain message and one next step** (part of each feature)
  The store is closed or paused; an item sold out after you added it ("Iced Latte sold out, so we took it out"); a price changed; no internet while placing the order; payment not confirmed; the order was declined.

## 5. Good to have

### Functions

- [ ] **G1. Favourite stores** (S). A heart on each store, favourites first on Home. The Log in screen already promises this.
- [ ] **G2. Search everything from Home** (M). Every store and every dish in one search box.
- [ ] **G3. Store promos and announcements** (M). On Home and the store page, posted from the store manager. The database already has a place for them.
- [ ] **G4. "Best seller" and "New" badges** (S). The database already has a "featured" flag for products.
- [ ] **G5. Filters on the Stores tab** (S). Food, Beverages, Open now.
- [ ] **G6. Sign in with Google** (S). One tap, and it works on the free plan.
- [ ] **G7. Hide a store until it's ready** (S). A "Published" switch, so a half-set-up store doesn't appear to customers. The database already supports it.
- [ ] **G8. Loyalty stamps on the member ticket** (L). For example "buy 9, the 10th is free", per store. It fits the ticket design you already have.
- [ ] **G9. Rate your order after pickup** (M). Stars and a short note, only from real orders.
- [ ] **G10. Share or save a receipt** (S).
- [ ] **G11. "3 orders ahead of you"** (S). A simple wait estimate on the tracking screen.
- [ ] **G12. Filipino / Taglish option** (M).
- [ ] **G13. "You're offline" banner** (S). Menus still show from the last visit.
- [ ] **G14. Crash reports and simple usage numbers** (S). To learn what breaks on real phones.
- [ ] **G15. Share a store** (S). A link to the store and the app download, for the marketing side of your brief.

### Design

- [ ] **GD1. A small celebration when the order is ready** (S). The splash's sparkles and a short vibration.
- [ ] **GD2. Store cover photos** (S). A wide photo at the top of the store page (the database already allows one).
- [ ] **GD3. Dark mode** (M). The navy brand suits it.
- [ ] **GD4. Shimmer placeholders while a menu loads** (S), instead of a spinner.

## 6. Small fixes I noticed

- [ ] **F1. A password sits in a plain file.** [Products/firebase-config.js](../Products/firebase-config.js) holds the admin account's password and isn't excluded from Git. If this project goes on GitHub or gets shared, anyone could edit every store. Exclude the file, and change the password if it was ever shared.
- [ ] **F2. The version number is typed by hand** on the About screen (1.0.0), so it will fall out of step. Read it from the app build instead.
- [ ] **F3. Garbled sample text in one screenshot.** `design/screens/25_store_page_terms.png` shows "1â€“3 days" and "â€¢" because the screenshot script's sample text got mangled. The real app is fine (screenshot 26 shows it correctly).
- [ ] **F4. Three speed tests look for the old "Order now" button**, which no longer exists. Update or delete them.

## 7. Suggested order

1. **The order flow, on the free plan:** M11, MD1, M8 + MD3, M1, M2 + MD2, M3, M4 (GCash by hand), M5 + MD4, M6, M7, M10, MD5, and M9 inside the app. At the end you can demo it on two phones: a customer orders, the store accepts and marks it ready, the customer picks it up.
2. **Notifications and automatic payment,** after switching to Blaze: M9 as a real notification, then D1-B if you want it.
3. **Before real customers:** M12, F1 to F4, and the good-to-haves you pick.

## How to approve

Tick the boxes here, or reply with something like:

> Approve all must-haves. D1 A, D2 later, D3 A, D4 yes. Also G1, G3, GD1.

Next I'll write the detailed design for step 1 and go through it with you before any code is written.
