// The real Firebase connection. Nothing here runs at import time: the app is
// started on the first request, so tests and other modules load without keys.
import { initializeApp, getApps, cert } from 'firebase-admin/app';
import { getFirestore, FieldValue } from 'firebase-admin/firestore';
import { getAuth } from 'firebase-admin/auth';
import { getMessaging } from 'firebase-admin/messaging';
import { readOrder } from './orders.js';

let app;
function firebaseApp() {
  if (app) return app;
  app = getApps()[0] ?? initializeApp({
    credential: cert(JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT)),
  });
  return app;
}

export const database = () =>
  getFirestore(firebaseApp(), process.env.FIRESTORE_DATABASE_ID ?? 'default');

const ALREADY_EXISTS = 6; // gRPC code

const chunks = (list, n) => {
  const out = [];
  for (let i = 0; i < list.length; i += n) out.push(list.slice(i, i + n));
  return out;
};

/** The store interface over Firestore (see test/memory.mjs for the fake). */
export function firestoreStore(db) {
  return {
    async getOrder(id) {
      const snap = await db.collection('orders').doc(id).get();
      return snap.exists ? readOrder(id, snap.data()) : null;
    },
    async isMember(storeId, uid) {
      return (await db.collection('members').doc(`${storeId}_${uid}`).get()).exists;
    },
    async memberUids(storeId) {
      const snap = await db.collection('members').where('storeId', '==', storeId).get();
      return snap.docs.map((d) => d.data().uid).filter((u) => typeof u === 'string');
    },
    async devicesOf(uids) {
      if (uids.length === 0) return [];
      const out = [];
      for (const chunk of chunks(uids, 30)) {
        const snap = await db.collection('pushDevices').where('uid', 'in', chunk).get();
        for (const d of snap.docs) {
          const { token, platform } = d.data();
          out.push({ id: d.id, token, platform });
        }
      }
      return out;
    },
    async claimSend(key) {
      try {
        await db.collection('pushSent').doc(key).create({ at: FieldValue.serverTimestamp() });
        return true;
      } catch (err) {
        if (err?.code === ALREADY_EXISTS) return false;
        throw err;
      }
    },
    async releaseClaim(key) {
      await db.collection('pushSent').doc(key).delete();
    },
    async putDevice(id, { uid, token, platform }) {
      await db.collection('pushDevices').doc(id)
        .set({ uid, token, platform, updatedAt: FieldValue.serverTimestamp() });
    },
    async deviceOwner(id) {
      const snap = await db.collection('pushDevices').doc(id).get();
      return snap.exists ? (snap.data().uid ?? null) : null;
    },
    async deleteDevice(id) {
      await db.collection('pushDevices').doc(id).delete();
    },
  };
}

/** Checks a Firebase sign-in token; resolves to the uid or throws. */
export function adminAuth() {
  return {
    async verify(idToken) {
      return (await getAuth(firebaseApp()).verifyIdToken(idToken)).uid;
    },
  };
}

const MULTICAST_MAX = 500; // tokens per FCM call

/** The sender interface over Firebase Cloud Messaging (see test/memory.mjs for the fake). */
export function fcmSender() {
  return {
    async send(tokens, message) {
      const messaging = getMessaging(firebaseApp());
      const out = [];
      for (const chunk of chunks(tokens, MULTICAST_MAX)) {
        const res = await messaging.sendEachForMulticast({ tokens: chunk, ...message });
        for (const r of res.responses) {
          out.push(r.success ? { ok: true } : { ok: false, code: r.error?.code });
        }
      }
      return out;
    },
  };
}

let deps;
/** What the api files use for real requests; built once, on first use. */
export function realDeps() {
  deps ??= { store: firestoreStore(database()), auth: adminAuth(), sender: fcmSender() };
  return deps;
}
