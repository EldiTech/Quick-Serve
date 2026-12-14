// One small change to one document, saved the way the app saves owner
// changes: in a transaction (it needs the server, so nothing waits in a
// queue offline and lands later), with a time limit. Any failure is
// Error(NOT_SAVED). If the save finishes after the limit, onLate(ok) says
// how it went.

import {
  runTransaction, serverTimestamp,
} from 'https://www.gstatic.com/firebasejs/11.10.0/firebase-firestore.js';
import { NOT_SAVED } from '../lib/orders.js';
import { withDeadline } from '../lib/deadline.js';

const TIMEOUT_MS = 15_000;

export async function saveFields(db, ref, fields, onLate) {
  try {
    await withDeadline(runTransaction(db, async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists()) throw new Error('missing');
      tx.update(ref, { ...fields, updatedAt: serverTimestamp() });
    }), TIMEOUT_MS, onLate);
  } catch (err) {
    console.error('Not saved', err);
    throw new Error(NOT_SAVED);
  }
}
