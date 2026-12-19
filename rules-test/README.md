# Rules tests

These tests check `../firestore.rules` on the Firestore emulator. They cover:

- **Orders:** who may create, read, list and change an order. Customers send payment proof and cancel. Store owners confirm or reject the payment, move the order along, and decline it.
- **Receipts:** `orders/{id}/files/receipt`, its size limit, and who may read it.
- **Chat:** `orders/{id}/messages`. Only the order's customer and its store's owners write, only while the order is confirmed, preparing or ready, and each message must move the order's `chat` counts by one. Messages are never changed or deleted. Reading sets your own unread count to 0, and chat writes never stamp `updatedAt`.
- **Store settings:** an owner pausing their store, setting GCash, and switching a menu item off.
- **Invites:** claiming an owner invite code.
- **Push collections:** `pushDevices` and `pushSent` belong to the notification server (Admin SDK). No signed-in client may read, list or write them.

They run against the made-up project `demo-quickserve`, so they can never touch the real database.

## What you need

- **Node 24.12 or newer.**
- **Java 21**, because the emulator runs on it. Install it with:

  ```
  winget install --id EclipseAdoptium.Temurin.21.JDK -e
  ```

## Run them

The first time, from this folder:

```
npm install
```

Then, from the project folder (one level up), in Git Bash:

```
PATH="/c/Program Files/Eclipse Adoptium/jdk-21.0.13.10002-hotspot/bin:$PATH" \
  npx --yes firebase-tools emulators:exec --only firestore --project demo-quickserve \
  "node --test rules-test/orders.test.mjs"
```

Newer Firebase tools (15 and up) need Java 25. With Java 21, write `firebase-tools@14` in place of `firebase-tools` in the command above.

The `PATH=` part is only needed in a terminal that was already open when Java was installed. Your Java folder's name may differ; check it with:

```
ls "/c/Program Files/Eclipse Adoptium/"
```

A good run ends with `ℹ fail 0`.

## Before deploying the rules

Run these tests. Deploy only when they all pass:

```
npx --yes firebase-tools deploy --only firestore:rules --project quick-serve-7ec9c
```
