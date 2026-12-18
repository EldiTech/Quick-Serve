# Order chat: the customer and the store talk on each order

Approved 2026-12-17 (short design: the design was agreed in conversation).

## Intent

A chat on each order between the customer and the store. It lets them sort out the small things after paying, like running late, swapping a sold-out item or where to collect, without a phone call. It opens when the store accepts the order and closes once the customer has picked it up.

## Goals

- **When it's open:** while the order is **Payment confirmed**, **Preparing** or **Ready for pickup** (status `confirmed`, `preparing`, `ready`).
  - There's no chat while the order waits for payment (`sent`).
  - It closes at **Picked up**, and also when the store **declines** the order, which a store can do after confirming.
  - A cancelled order never had a chat, because customers can only cancel while it's `sent`.
- **Customer, in the app:** once the order screen shows Payment confirmed, a **Chat with {store}** button appears next to Call store.
  - Quick replies: "On my way", "I'm here", "Running late".
- **Store, in the app's store screen and on the website (`/store`):** the same chat on the order's screen.
  - Quick replies: "Almost ready", "Running a little late", "One item is sold out. Is a swap okay?"
  - On the board, an order with unread messages shows a count.
  - A new message rings, as a new order does.
- **Customer's unread messages:** a dot and "1 new message" ("3 new messages") on the order's card on Home and on its row in the Orders tab.
- **When it closes:** the text box goes away. The messages stay readable on the order for both sides, as a record if there's ever a disagreement about a swap or a refund.
- **Rules:**
  - Text only, 1–500 characters.
  - Either side can write first.
  - Only the order's customer and that store's owners can read or write.
  - Messages are never edited or deleted.
  - A message shows "Sending…" until it's saved. If it fails, it shows "Not sent. Tap to try again." and the words are kept.
  - The database itself refuses messages outside the open steps; hiding the box in the app isn't what stops them.

## Non-goals

- Phone notifications while the app or page is closed. Those need Blaze, Firebase's paid plan; see D2 in the [app review](../../2026-12-13-app-review.md).
- Photos, voice, "Seen" marks, typing dots.
- Chat before the payment is confirmed, or with QuickServe staff.
- Editing, deleting, blocking or reporting messages.

## Anti-goals

- **A chat open outside its window.** The rules check the order's status on every message.
- **A message that looks sent but isn't.**
  - Sending runs in a transaction, which needs the server, so nothing waits offline to arrive by itself later.
  - "Sending…" only clears once the message is saved.
- **A store that misses a message because it runs orders on the website.** The chat is on both the app and the website, with the same words.
- **Chat activity moving the order.** Messages and read marks never touch `status`, `payment` or `updatedAt`. These features read `updatedAt` and must not move when someone chats:
  - the store's "Done today" list
  - Home's card for an order declined in the last 24 hours
  - the "This order changed…" check
- **Breaking what exists.** Every existing app test, website test and rules test keeps passing.

## Constraints

- **Firebase's free plan:** Firestore only. No Cloud Functions, no Cloud Storage, no push notifications.
- **The database** is the named Enterprise database `default`. It creates no index by itself, so the messages query's index is declared in `firestore.indexes.json`.
- **The app** (Flutter) and **the store website** (plain ES modules, Firebase JS SDK 11.10.0) say and do the same things.
- **Rule changes** are tested on the emulator (`rules-test/`, Java 21, installed) before they're deployed.

## Approaches

1. **Messages in Firestore under each order, with live listeners (picked).**
   - It works on the free plan.
   - The rules can lock the chat to the open steps.
   - The unread counts ride on the order document, so the board, Home and the Orders tab get them from the order streams they already have.
   - Cost: alerts only reach someone with the app or page open.
2. **The same, plus push notifications** through Cloud Functions and Firebase Cloud Messaging. Alerts would arrive with the app closed, but this needs Blaze (a card on file). Deferred, per the app review's D2.
3. **Hand off to Messenger, SMS or a call.** Nothing to build, but it can't open and close with the order, it leaves the app, and it exposes personal numbers.

## How it works (Claude's calls; the conversation didn't cover these)

- **Messages:**
  - Stored at `orders/{orderId}/messages/{messageId}` = `{from: 'customer' | 'store', uid, text, createdAt}`.
  - The id is made on the device before sending, so "Tap to try again" can never post the same message twice.
- **Counts on the order:** `chat: {count, customerUnread, storeUnread, last}`.
  - Sending a message adds one to `count` and one to the other side's unread count, and sets `last` to the message's id, in the same write as the message. The rules require this: counts move only with the one new message `last` names, and a message is accepted only if the order names it. So every count matches a real message. *(Added after the review.)*
  - Opening the chat sets your own unread count to 0. The mark also writes `count` as the screen saw it: if a newer message got in first (a mark sent with no signal arriving late), that would lower `count`, so the rules refuse it and the newer message stays unread. *(Added after the review.)*
  - Neither change stamps `updatedAt`.
- **Sending:** one transaction with a 15-second limit, like every other order change. It re-reads the order, then:
  - If the chat has closed, nothing is written and the message shows "Not sent: this chat has closed."
  - If the message id is already saved, the message was sent and nothing more is written.
  - Otherwise it writes the message and the counts.
- **Reading:**
  - The chat screen streams the newest 200 messages, oldest at the top.
  - While the chat is on screen and your unread count is above 0, it's set back to 0. "On screen" means someone can see it: not while the app is in the background, or the website's tab is hidden; the mark goes when they come back. *(Added after the review.)*
  - A message from the other side is read aloud to screen readers as it arrives ("Drip & Co: Almost ready"); the website's list does this as a polite live region. *(Added after the review.)*
- **A message that can't go out once the chat has closed** shows "Not sent: this chat has closed." with no retry, also when it had already shown "Not sent. Tap to try again." or the close raced the send. *(Added after the review.)*
- **The website's order panel** redraws only the chat when nothing but the chat's counts changed. *(Added after the review.)*
- **The store screen's Orders tab badge** counts orders with a receipt waiting **or** unread messages, so a ring heard from the Menu tab has a visible reason.
- **A finished order** shows a **See chat** button when it had messages (`chat.count > 0`). An open order always shows the chat button.
- **Closed-chat line:**
  - "This chat closed when the order was picked up."
  - "This chat closed when the order was declined."
- **Index:** `messages` (collection scope): `createdAt` ↓ (newest first, for the newest-200 query).

## Left to the builder

- **Layout within the brand:**
  - `Brand.text` and the `Brand` colours
  - the existing cards
  - 48-point tap targets
  - `Semantics` labels on icon-only buttons
  - the website's `css/styles.css` tokens
- **The empty chat's wording.**
- **The bubble and quick-reply styling.**
