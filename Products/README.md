# QuickServe website and store manager

Five pages, served from this folder. They run on this computer only: the server answers on 127.0.0.1, so nothing outside this computer can reach them.

| Address | What it is | For |
|---|---|---|
| http://localhost:5173/ | The landing page: what QuickServe is, how ordering works, the stores (live from the app), and a section for store owners. | Everyone |
| http://localhost:5173/signup | Create an account: the same customer account the app makes. | Customers |
| http://localhost:5173/download | The app's download page: the Android app file, how to install it, and answers to common questions. | Customers |
| http://localhost:5173/store | Run your store: orders, menu, settings. | Store owners linked in the app |
| http://localhost:5173/manage | The store manager: stores, menus and add-ons. | QuickServe staff only |

## Run it

Double-click `tools/start.cmd` (or run `node tools/serve.mjs` from this folder). It opens the landing page. Store owners sign in from there (**Store owner sign in**, which opens http://localhost:5173/store). The staff store manager has no link: open http://localhost:5173/manage.

Staff sign-in: username `quickserve2026` and the staff password (kept by QuickServe, never written in this repository).

## The app download

`/download` offers the Android app as a file, `downloads/QuickServe.apk`, with its version, size, date and checksum read from `downloads/app.json`. If the file is missing the button is replaced by a short "not available right now" note.

To put a new build there:

1. `flutter build apk --release` (from the project folder)
2. `node tools/publish-apk.mjs` (from this folder)

The script copies the build, reads the version from `pubspec.yaml` and writes `app.json`. The `.apk` (about 60 MB) and `app.json` are both committed, because the download button points at the committed file.

Notes: the release build is currently signed with the debug key (`android/app/build.gradle.kts`), which is fine for people installing from this page but not for the Play Store. And phones can't reach this local server (it answers on 127.0.0.1 only): to let people download the app, the site has to be put online.

## Putting it online

The public pages (landing, sign-up, download, store owners) are on Firebase Hosting: https://quick-serve-7ec9c.web.app. `firebase.json` lists what is left out: **the store manager (`manage.html`, `js/manage.js`) and the `tools/` and `test/` folders never go online**. So the staff store manager works only on this computer, and on the live site `/manage` is a 404. Run the store manager here with `tools/start.cmd`.

To redeploy: `npx firebase-tools deploy --only hosting` from the project folder (sign in first with `firebase login`).

**The app file is served from GitHub, not Firebase.** Firebase's free plan (Spark) refuses Android apps as "executable files", so `**/*.apk` is in the hosting ignore list and the download button links to the file in the repository (`raw.githubusercontent.com/EldiTech/Quick-Serve/main/Products/downloads/QuickServe.apk`). To release a new build: run the two steps under "The app download", then `git add Products/downloads`, commit and push. The button gets the new file within minutes. Each committed build adds about 60 MB to the repository for good, so release only builds you mean to hand out. (If the project moves to the Blaze plan, the file can be hosted here instead.)

## Accounts

- **Create account** (`/signup`) makes a customer account, saved the way the app saves one: a Firebase account plus `users/{uid}` with `name`, `email`, `phone` and `createdAt`. Passwords need 8+ characters. Firebase emails a link to confirm the address; the person then logs in to the QuickServe app with that email.
- **Staff sign in** (`/manage`, opened by its address) lets in QuickServe staff only. A customer account that tries is told "… isn't a store owner account, so it can't open the store manager" and is signed out.
- An owner is a Firebase account with a document in the `admins` collection, named by the account's uid. **No page can make one**: `firestore.rules` lets no browser write `admins`. Owners are added by hand, in the Firebase console (or with the project's admin credentials).
- Today there is one staff account, `quickserve2026`. Every staff account can edit every store.
- Signing up on one tab never signs out an owner on another: the sign-up page keeps the new account in memory only, and signs it out when done.

## How sign-in works

- A username with no `@` (`quickserve2026`) is the Firebase account `<username>@quickserve.local`. An email is used as typed. Either way Firebase checks the password; the page stores no password of its own (`js/lib/owner-login.js`).
- That Firebase user is listed in `admins`, which is what lets it write stores. To revoke access, delete its document there (or the user in Firebase Auth). To change the password, change it in Firebase Auth (console, or with the project's admin credentials).
- No page loads `js/firebase/firebase-config.js` any more (a test checks this): every page uses `js/firebase/firebase-public.js`, the project's public web settings, which are not secret.

## Store owners (`/store`)

- **Who can sign in:** anyone with a QuickServe app account that is linked to a store. Owners link their account in the app with an invite code from QuickServe (**Profile → I run a store**). They sign in here with the same email and password. An account with no store is told how to link it in the app; the website can't link one. An owner of more than one store picks which to run, and can switch.
- **Orders:** the store's orders, live, in five columns: New, To prepare, Preparing, Ready and Done today (since midnight, Manila time). Search by pickup code. Click an order to see its items, the customer (with Call), the GCash receipt (click to enlarge) and the next step: Payment received, Payment not found (with a reason), Start preparing, Ready for pickup, Picked up, or Decline (with a reason). Same steps and words as the app. If the order changed on another device first, the tap changes nothing and says so.
- **Chat:** an order's panel has a chat with its customer, open from Payment confirmed through Preparing and Ready for pickup. Quick replies send at once; Enter sends, Shift+Enter starts a new line. Messages are text only (up to 500 characters) and can't be edited or deleted. A message that doesn't go through says **Not sent. Tap to try again.** Once the order is picked up, declined or cancelled, nobody can write, but the messages stay readable.
- **Ringing:** a chime plays when an order arrives, a receipt comes in or a customer writes in an order's chat, but only while the page is open, and only after the page has been clicked once (browsers block sound until then). If it was blocked, a **Turn on order sound** button appears. An order with unread messages says so on its card (**1 new message**). The tab's title shows how many orders need a look (receipts waiting or unread messages), e.g. `(2) Orders · QuickServe`.
- **Menu:** each item's Available / Sold out switch, 20 items to a page (search covers the whole menu).
- **Settings:** pause new orders, preparation time (1–240 minutes), how many days ahead customers must order (0–30), and the GCash QR picture, number and name customers pay to.
- It loads only the public settings (`js/firebase/firebase-public.js`), so it goes online with the public pages. Everything it changes, the database rules already let a store's owner change.

## Using the store manager

- **Stores** (the first screen) shows every store as it appears in the app. Search or filter by Food / Beverages, then click a store to manage it. **Add store** is at the top right.
- **A store's page** has the store's details on the left (with **Edit store**) and two tabs on the right: **Products** and **Add-ons**. Flip a product's switch to mark it sold out or back in stock; it updates the app straight away.
- Every form shows a live preview of how the store or product will look in the app.
- **Invite owner** (under Edit store) links a store's owner to the store, so they can take its orders in the app. It makes a one-time code, valid for 7 days, and shows it with a **Copy** button. Send it to the owner. They sign in to the QuickServe app, open **Profile**, tap **I run a store** and type the code. A code works once; press **Invite owner** again for another person or a new code.

## How it works

- Stores are documents in the `stores` collection of the `default` database. The app, the landing page and the store manager all listen to that collection live, so a new store appears everywhere straight away. They list stores the same way: by `order`, then by name.
- Each store has `name`, `category`, `tile` (royal, bun, navy, sky or lettuce), `order` and `createdAt`.
- `pickupNote` (optional, up to 200 characters) holds the store's terms, such as reservations and refunds. The app shows it at the top of the store page under "Before you order". Fill it in with the "Terms before ordering" box, or leave the box empty to remove it.
- Where to find the store, set in the store form, all optional: `address` (up to 200 characters; tapping it in the app opens directions), `phone` (up to 24 characters; the app shows a **Call** button) and `geo` (`{lat, lng}`, the map pin). For the pin, copy the numbers from Google Maps (right-click the place, then click the numbers at the top) and paste them as `latitude, longitude`, e.g. `14.5995, 120.9842`. A pin outside the Philippines is refused. With a pin, directions go to that exact spot; without one, the app searches for the address. Empty a box to remove it.
- Pickup, set in the store form: `hours` (`{mon: {open: '08:00', close: '21:00'}, …}`, Philippine time; a missing day is closed), `prepMinutes` (usual prep time, 1–240, the app assumes 15) and `leadDays` (order at least this many days ahead, 0–30). The app's checkout only offers times inside the hours, and **a store with no hours can't take orders in the app**.
- A product's `optionGroups`: `Size` (any number of sizes; each price is the full price), then up to 7 choice groups such as Sugar or Ice (`{name, min, max, options: [{name, price, default?}]}`; prices are extras). A group is one of: customer must pick one, pick one (optional), pick up to N, or pick at least one, up to N. A product with a single size opens as One price, at that size's price. "Copy these choice groups to every product in …" gives the other products in that section the same groups (the one being edited gets them when you save it) and keeps each product's own sizes. The rules come from `js/lib/choices.js`.
- `firestore.rules` (one folder up) lets only admins write stores. Anyone may read them.
- An invite is `invites/{code}`: `{storeId, createdBy, createdAt, expiresAt, usedBy: null}`. Codes are 8 characters from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` (no I, O, 0 or 1). When the owner types it, the app marks it used and adds `members/{storeId}_{uid}`, in one step. Only admins can make invites.
- Moving between the three pages animates: the bar and the QuickServe mark stay put while the page underneath fades and settles. On the landing page, parts rise in as they come into view. While `/store` and `/manage` open, they show the QuickServe plate with a turning dashed rim, and while orders or a menu load, faint placeholders in their shape. Empty places get drawings in the app's style: a street of shops beside the landing page's store list and in the navy panel next to sign-in and sign-up on wide screens, and a counter with a bell on an empty board. The loading pictures and drawings are CSS plus SVG files in `img/art/`. With "reduce motion" turned on in the system settings, nothing moves except the opening plate's dashed rim, which keeps turning slowly. Without JavaScript every part of the landing page still shows.
- `node tools/shots.mjs` takes screenshots of the pages, these pictures included, into `../build/web-shots/` (`--reduce` for reduce motion, `--only <name>` for one). It runs the local server and Edge or Chrome on its own.

## Files

The four pages sit at the top because their addresses come from their file names (`/signup` is `signup.html`). Everything else is grouped by what it is:

```
Products/
  index.html  download.html  signup.html  manage.html   the four pages
  css/        styles.css (shared by all pages), landing.css, download.css
  js/         landing.js, download.js, signup.js, manage.js (the store manager)
    lib/        shared pieces, below
    firebase/   firebase-public.js
  img/  fonts/  downloads/                              pictures, the Nunito font, the app file
  tools/      serve.mjs, shots.mjs, publish-apk.mjs,    run on this computer; never put online
              start.cmd
  test/                                                 run: node --test "test/*.test.mjs"
```

- Each page loads its own `js/<page>.js` and `css/styles.css`; the landing and download pages also load `css/landing.css`, and the download page `css/download.css`.
- `js/lib/`: shared pieces. `stores.js` (how the app draws a store), `choices.js` (sizes, choice groups and pickup hours), `details.js` (the map pin and invite codes), `owner-login.js`, `account-errors.js` (Firebase errors in plain words), `validate.js` (the sign-up checks, same as the app's), `transitions.js` (page hand-offs), `page-motion.js` (the rise-in and top-bar shadow the landing and download pages share), `download-info.js` (how the download page words the file's details).
- `js/firebase/firebase-public.js`: public web settings, used by every page.
- `tools/serve.mjs`: the local server. `/signup` serves `signup.html`, `/download` serves `download.html`, the app file is sent as a download, an address ending in `/` redirects to the same address without it, and the tools, this README and the tests are not served.
- `tools/publish-apk.mjs`: puts a new build on the download page; `downloads/` holds the app file and `app.json`.
- `img/menu/`: the drink photos the landing page shows (from Drip & Co's menu).

## Earlier versions

- `design/legacy/store-manager-2026-12-13-before-landing/` (one folder up): the store manager as it was just before the landing page was added.
- `design/legacy/store-manager-2026-12-13/`: the version before that.

Neither copy includes `firebase-config.js`, and both still import it, so neither runs as it is.
