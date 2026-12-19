# QuickServe notify server

A small Vercel project (free Hobby plan) that sends order notifications through
Firebase Cloud Messaging (free Spark plan). It has no screens: the app and the
website call it after an order is placed or changed.

## What it does

- `POST /api/devices` `{token, platform}` (`platform` is `android` or `web`):
  saves this phone or browser's push token under the signed-in account. A token
  already saved moves to the new account.
- `DELETE /api/devices` `{token}`: removes the token, only if it is saved under
  the signed-in account (call it before signing out).
- `POST /api/notify` `{orderId}`: reads the order, works out from its real state
  which notification is due, and sends it to the right devices. Answers
  `{sent: n}`. Nothing the caller says changes what is sent, so a repeated call
  sends nothing twice, and an order changed more than 10 minutes ago sends
  nothing.

Every call needs `Authorization: Bearer <Firebase ID token>`. Browsers are only
answered from the origins in `ALLOWED_ORIGINS`.

Who may ask: for placed, receipt and cancelled the order's own customer; for
confirmed, rejected, ready and declined an owner of the order's store.

## Settings (environment variables)

| Name | What it is |
| --- | --- |
| `FIREBASE_SERVICE_ACCOUNT` | the whole service-account JSON of the Firebase project, piped in from its file as one value (see Deploy) |
| `FIRESTORE_DATABASE_ID` | `default` (the database is named `default`, not `(default)`) |
| `ALLOWED_ORIGINS` | `https://quick-serve-7ec9c.web.app,https://quick-serve-7ec9c.firebaseapp.com,http://localhost:5173` |

The service-account key is never committed or copied into the app or website;
it lives only in this setting on Vercel.

## Test

```
cd server
npm install
npm test
```

The tests use in-memory fakes and need no settings or network.

## Deploy

1. Make a free Vercel account (Hobby plan) at vercel.com.
2. `npx vercel login`
3. From `server/`: `npx vercel link` (create a new project; when asked for the
   root directory, stay in `server/`).
4. Add the three settings, once each, for Production. The service-account key is
   piped in from its file, never pasted or printed (the file is in the repo
   root, named `quick-serve-7ec9c-firebase-adminsdk-...json`, and ignored by
   git):

   ```
   npx vercel env add FIREBASE_SERVICE_ACCOUNT production < ../<the adminsdk key file>.json
   npx vercel env add FIRESTORE_DATABASE_ID production
   npx vercel env add ALLOWED_ORIGINS production
   ```

   For the last two, type the values from the table above when asked.
5. `npx vercel deploy --prod`

The address Vercel prints is the one the app and website call: put it in
`lib/notify/server.dart` (`notifyServerUrl`) and
`Products/js/firebase/firebase-public.js` (`notifyServer`). Both are empty
until then, and nothing is sent while they are.

## Firebase checks, once

- Deploy the Firestore indexes the server's queries use:
  `npx firebase-tools deploy --only firestore:indexes` (from the repo root).
- In the Firebase console, Project settings, Cloud Messaging, check that
  "Firebase Cloud Messaging API (V1)" is enabled.
