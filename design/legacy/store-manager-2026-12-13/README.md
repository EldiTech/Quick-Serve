# QuickServe store manager

A small page for adding the stores that show up on the app's Home and Stores screens. It runs on this computer only.

## Run it

Double-click `start.cmd` (or run `node serve.mjs`), then open http://localhost:5173.
Sign in with username `admin` and password `admin`.

## How sign-in works

- `admin` / `admin` is only a gate on the page (see `firebase-config.js`). Firebase itself needs passwords of 6+ characters, so behind the gate the page signs in to Firebase as `admin@quickserve.local`, using a long random password stored in `firebase-config.js`.
- That Firebase user is listed in the `admins` collection, which is what lets it write stores. To revoke access, delete its document there (or the user in Firebase Auth).
- Keep `firebase-config.js` private. Anyone who has it can edit the app's stores.

## How it works

- Stores are documents in the `stores` collection of the `default` database. The app listens to that collection live, so a new store appears in the app straight away.
- Each store has `name`, `category`, `tile` (royal, bun, navy, sky or lettuce), `order` and `createdAt`.
- `pickupNote` (optional, up to 200 characters) holds the store's terms, such as reservations and refunds. The app shows it at the top of the store page under "Before you order". Fill it in with the "Terms before ordering" box, or leave the box empty to remove it.
- `firestore.rules` (one folder up) lets only admins write stores. Anyone may read them.
