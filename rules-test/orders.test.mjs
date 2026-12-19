// The Firestore rules for orders, receipts, the chat on each order, store
// settings and invite claims, run against the emulator. See README.md for
// how to run them.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  Bytes,
  Timestamp,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  runTransaction,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
// The website's own reading of an order and its message counts, so the send
// below is the one the website makes (the app's is the same shape).
import { chatBump } from '../Products/js/lib/chat.js';
import { chatOpen, orderOf } from '../Products/js/lib/orders.js';

const DAY = 24 * 60 * 60 * 1000;
const CURRENT = ['sent', 'confirmed', 'preparing', 'ready'];

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-quickserve',
    firestore: {
      rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
      host: '127.0.0.1',
      port: 8080,
    },
  });
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'stores/drip-and-co'), { name: 'Drip & Co' });
    await setDoc(doc(db, 'stores/west-side'), { name: 'West Side' });
    await setDoc(doc(db, 'stores/paused-shop'), { name: 'Paused', paused: true });
    await setDoc(doc(db, 'stores/drip-and-co/menu/latte'), {
      name: 'Iced Latte',
      price: 98,
      available: true,
    });
    await setDoc(doc(db, 'members/drip-and-co_owner'), {
      storeId: 'drip-and-co',
      uid: 'owner',
      role: 'owner',
    });
    await setDoc(doc(db, 'members/west-side_other'), {
      storeId: 'west-side',
      uid: 'other',
      role: 'owner',
    });
  });
});

after(async () => {
  await env?.cleanup();
});

/** Firestore as [uid] (alice and bob are customers; owner runs Drip & Co),
 *  with a confirmed email unless [verified] is false. */
const as = (uid, { verified = true } = {}) =>
  env.authenticatedContext(uid, { email: `${uid}@example.com`, email_verified: verified }).firestore();

/** Keys set to undefined are left out. */
const without = (data) =>
  Object.fromEntries(Object.entries(data).filter(([, v]) => v !== undefined));

/** A valid new order from alice, as the app sends it. */
function newOrder(overrides = {}) {
  return without({
    uid: 'alice',
    storeId: 'drip-and-co',
    storeName: 'Drip & Co',
    customer: { name: 'Ana', phone: '09171234567' },
    items: [{ name: 'Iced Latte', qty: 1 }],
    total: 98,
    pickup: { asap: true, at: Timestamp.fromMillis(Date.now() + 15 * 60000) },
    termsAccepted: false,
    status: 'sent',
    payment: { state: 'due' },
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    ...overrides,
  });
}

/** Writes an order with the rules off. */
async function seedOrder(id, overrides = {}) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(
      doc(ctx.firestore(), 'orders', id),
      newOrder({ createdAt: Timestamp.now(), updatedAt: Timestamp.now(), ...overrides }),
    );
  });
}

function receipt(size = 1000) {
  return {
    data: Bytes.fromUint8Array(new Uint8Array(size)),
    type: 'image/jpeg',
    w: 10,
    h: 10,
    createdAt: serverTimestamp(),
  };
}

/** Puts a receipt on an order with the rules off. */
async function seedReceipt(orderId) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'orders', orderId, 'files', 'receipt'), receipt());
  });
}

/** An update to orders/[id] as [uid], stamped with the request time. */
const change = (uid, id, fields) =>
  updateDoc(doc(as(uid), 'orders', id), { ...fields, updatedAt: serverTimestamp() });

test('customer creates a valid order', async () => {
  await assertSucceeds(setDoc(doc(as('alice'), 'orders/new1'), newOrder()));
});

test('create refused: payment not due', async () => {
  await assertFails(
    setDoc(doc(as('alice'), 'orders/new1'), newOrder({ payment: { state: 'received' } })),
  );
  // The shape part 1's app sends, with no payment at all.
  await assertFails(
    setDoc(
      doc(as('alice'), 'orders/new2'),
      newOrder({ payment: undefined, updatedAt: undefined }),
    ),
  );
});

test('create refused: store paused', async () => {
  await assertFails(
    setDoc(
      doc(as('alice'), 'orders/new1'),
      newOrder({ storeId: 'paused-shop', storeName: 'Paused' }),
    ),
  );
});

test("create refused: in someone else's name", async () => {
  await assertFails(setDoc(doc(as('alice'), 'orders/new1'), newOrder({ uid: 'bob' })));
  await assertFails(setDoc(doc(env.unauthenticatedContext().firestore(), 'orders/new1'), newOrder()));
});

test('create refused: an email not yet confirmed', async () => {
  await assertFails(setDoc(doc(as('alice', { verified: false }), 'orders/new1'), newOrder()));
});

test('create refused: a pickup time in the past, or over 40 days ahead', async () => {
  const at = (ms) => ({ asap: false, at: Timestamp.fromMillis(Date.now() + ms) });
  await assertFails(setDoc(doc(as('alice'), 'orders/new1'), newOrder({ pickup: at(-60 * 60000) })));
  await assertFails(setDoc(doc(as('alice'), 'orders/new2'), newOrder({ pickup: at(41 * DAY) })));
  // A phone clock a few minutes slow is let through.
  await assertSucceeds(setDoc(doc(as('alice'), 'orders/new3'), newOrder({ pickup: at(-5 * 60000) })));
  await assertSucceeds(setDoc(doc(as('alice'), 'orders/new4'), newOrder({ pickup: at(30 * DAY) })));
});

test('create refused: an unknown store, or a store-made status', async () => {
  await assertFails(setDoc(doc(as('alice'), 'orders/new1'), newOrder({ storeId: 'no-such-store' })));
  await assertFails(setDoc(doc(as('alice'), 'orders/new2'), newOrder({ status: 'confirmed' })));
  await assertFails(setDoc(doc(as('alice'), 'orders/new3'), newOrder({ items: [] })));
  await assertFails(setDoc(doc(as('alice'), 'orders/new4'), newOrder({ total: -1 })));
  await assertFails(setDoc(doc(as('alice'), 'orders/new5'), newOrder({ extra: true })));
});

test('a 60-letter name with ñ is accepted (the app counts letters, not bytes)', async () => {
  const name = `${'a'.repeat(59)}ñ`; // 60 letters as the app counts them, 61 bytes
  await assertSucceeds(
    setDoc(doc(as('alice'), 'orders/new1'), newOrder({ customer: { name, phone: '09171234567' } })),
  );
});

test('create refused: no updatedAt', async () => {
  await assertFails(
    setDoc(doc(as('alice'), 'orders/new1'), newOrder({ updatedAt: undefined })),
  );
});

test('customer and store owner read the order; others cannot', async () => {
  await seedOrder('o1');
  await assertSucceeds(getDoc(doc(as('alice'), 'orders/o1')));
  await assertSucceeds(getDoc(doc(as('owner'), 'orders/o1')));
  await assertFails(getDoc(doc(as('bob'), 'orders/o1')));
  await assertFails(getDoc(doc(as('other'), 'orders/o1')));
});

test("customer lists own orders; owner lists the store's orders; others cannot", async () => {
  await seedOrder('o1');
  const orders = (uid) => collection(as(uid), 'orders');
  // The customer's queries (current orders, and the newest 50).
  await assertSucceeds(getDocs(query(orders('alice'), where('uid', '==', 'alice'))));
  await assertSucceeds(
    getDocs(
      query(orders('alice'), where('uid', '==', 'alice'), where('status', 'in', CURRENT)),
    ),
  );
  await assertSucceeds(
    getDocs(
      query(
        orders('alice'),
        where('uid', '==', 'alice'),
        orderBy('createdAt', 'desc'),
        limit(50),
      ),
    ),
  );
  // The store's queries (current orders, and everything changed today).
  await assertSucceeds(
    getDocs(query(orders('owner'), where('storeId', '==', 'drip-and-co'))),
  );
  await assertSucceeds(
    getDocs(
      query(
        orders('owner'),
        where('storeId', '==', 'drip-and-co'),
        where('status', 'in', CURRENT),
      ),
    ),
  );
  await assertSucceeds(
    getDocs(
      query(
        orders('owner'),
        where('storeId', '==', 'drip-and-co'),
        where('updatedAt', '>=', Timestamp.fromMillis(Date.now() - DAY)),
      ),
    ),
  );
  await assertFails(getDocs(query(orders('alice'), where('storeId', '==', 'drip-and-co'))));
  await assertFails(getDocs(query(orders('other'), where('storeId', '==', 'drip-and-co'))));
  await assertFails(getDocs(query(orders('bob'), where('uid', '==', 'alice'))));
  await assertFails(getDocs(orders('owner')));
});

test('receipt: customer uploads while due; not while checking; not over 614400 bytes; not another file name; not another customer', async () => {
  await seedOrder('o1');
  await seedOrder('checking', { payment: { state: 'checking' } });
  await seedOrder('rejected', { payment: { state: 'rejected', note: 'Amount was ₱100' } });
  const file = (uid, orderId, name = 'receipt') =>
    doc(as(uid), 'orders', orderId, 'files', name);

  await assertFails(setDoc(file('alice', 'o1'), receipt(614401)));
  await assertFails(setDoc(file('alice', 'o1', 'other'), receipt()));
  await assertFails(setDoc(file('bob', 'o1'), receipt()));
  await assertFails(setDoc(file('owner', 'o1'), receipt()));
  await assertSucceeds(setDoc(file('alice', 'o1'), receipt(614400)));
  await assertFails(setDoc(file('alice', 'checking'), receipt()));
  await assertSucceeds(setDoc(file('alice', 'rejected'), receipt()));
});

test('receipt: store owner reads it; another customer cannot', async () => {
  await seedOrder('o1', { payment: { state: 'checking' } });
  await seedReceipt('o1');
  const file = (uid) => doc(as(uid), 'orders/o1/files/receipt');
  await assertSucceeds(getDoc(file('owner')));
  await assertSucceeds(getDoc(file('alice')));
  await assertFails(getDoc(file('bob')));
  await assertFails(getDoc(file('other')));
});

test('send proof: after the receipt; not without it; ref must be 1-13 digits', async () => {
  await seedOrder('o1');
  await assertFails(change('alice', 'o1', { payment: { state: 'checking' } }));
  await seedReceipt('o1');
  await assertFails(change('alice', 'o1', { payment: { state: 'checking', ref: 'abc' } }));
  await assertFails(
    change('alice', 'o1', { payment: { state: 'checking', ref: '12345678901234' } }),
  );
  await assertFails(change('alice', 'o1', { payment: { state: 'checking', note: 'hi' } }));
  await assertFails(change('bob', 'o1', { payment: { state: 'checking' } }));
  await assertSucceeds(
    change('alice', 'o1', { payment: { state: 'checking', ref: '1234567890123' } }),
  );

  await seedOrder('o2');
  await seedReceipt('o2');
  await assertSucceeds(change('alice', 'o2', { payment: { state: 'checking' } }));
});

test('customer cannot mark paid, change the total or move the status', async () => {
  await seedOrder('o1', { payment: { state: 'checking' } });
  await seedReceipt('o1');
  await assertFails(change('alice', 'o1', { payment: { state: 'received' } }));
  await assertFails(
    change('alice', 'o1', { status: 'confirmed', payment: { state: 'received' } }),
  );
  await assertFails(change('alice', 'o1', { total: 1 }));
  await assertFails(change('alice', 'o1', { status: 'confirmed' }));
  await assertFails(change('alice', 'o1', { status: 'pickedUp' }));
});

test('customer cancels while sent; not after confirmed', async () => {
  await seedOrder('o1');
  await assertFails(change('bob', 'o1', { status: 'cancelled' }));
  await assertSucceeds(change('alice', 'o1', { status: 'cancelled' }));

  await seedOrder('o2', { status: 'confirmed', payment: { state: 'received' } });
  await assertFails(change('alice', 'o2', { status: 'cancelled' }));
});

test('owner confirms payment only while checking; other owners and the customer cannot', async () => {
  const confirm = { status: 'confirmed', payment: { state: 'received', ref: '123' } };
  await seedOrder('o1', { payment: { state: 'checking', ref: '123' } });
  await assertFails(change('other', 'o1', confirm));
  await assertFails(change('alice', 'o1', confirm));
  // The reference stays as the customer gave it.
  await assertFails(
    change('owner', 'o1', { status: 'confirmed', payment: { state: 'received', ref: '999' } }),
  );
  await assertSucceeds(change('owner', 'o1', confirm));

  await seedOrder('o2');
  await assertFails(
    change('owner', 'o2', { status: 'confirmed', payment: { state: 'received' } }),
  );
});

test('owner rejects payment with a 1-120 character note', async () => {
  await seedOrder('o1', { payment: { state: 'checking' } });
  await assertFails(change('owner', 'o1', { payment: { state: 'rejected', note: '' } }));
  await assertFails(
    change('owner', 'o1', { payment: { state: 'rejected', note: 'x'.repeat(121) } }),
  );
  await assertFails(change('owner', 'o1', { payment: { state: 'rejected' } }));
  await assertFails(
    change('alice', 'o1', { payment: { state: 'rejected', note: 'Amount was ₱100' } }),
  );
  await assertSucceeds(
    change('owner', 'o1', { payment: { state: 'rejected', note: 'x'.repeat(120) } }),
  );
});

test('owner moves confirmed → preparing → ready → pickedUp; no skipping', async () => {
  await seedOrder('o1', { status: 'confirmed', payment: { state: 'received' } });
  await assertFails(change('alice', 'o1', { status: 'preparing' }));
  await assertSucceeds(change('owner', 'o1', { status: 'preparing' }));
  await assertSucceeds(change('owner', 'o1', { status: 'ready' }));
  await assertSucceeds(change('owner', 'o1', { status: 'pickedUp' }));

  await seedOrder('o2', { payment: { state: 'checking' } });
  await assertFails(change('owner', 'o2', { status: 'ready' }));
  await assertFails(change('owner', 'o2', { status: 'preparing' }));

  await seedOrder('o3', { status: 'preparing', payment: { state: 'received' } });
  await assertFails(change('owner', 'o3', { status: 'pickedUp' }));
});

test('owner declines from sent, confirmed, preparing or ready with a reason; not after pickup; not without a reason', async () => {
  for (const status of ['sent', 'confirmed', 'preparing', 'ready']) {
    await seedOrder(status, { status });
    await assertSucceeds(change('owner', status, { status: 'declined', reason: 'Too busy' }));
  }
  await seedOrder('done', { status: 'pickedUp', payment: { state: 'received' } });
  await assertFails(change('owner', 'done', { status: 'declined', reason: 'Too busy' }));

  await seedOrder('o9');
  await assertFails(change('owner', 'o9', { status: 'declined' }));
  await assertFails(change('owner', 'o9', { status: 'declined', reason: '' }));
  await assertFails(change('owner', 'o9', { status: 'declined', reason: 'x'.repeat(121) }));
  await assertFails(change('alice', 'o9', { status: 'declined', reason: 'Too busy' }));
  await assertFails(change('other', 'o9', { status: 'declined', reason: 'Too busy' }));
});

test("after a cancel, the owner's confirm is refused", async () => {
  await seedOrder('o1', { payment: { state: 'checking' } });
  await seedReceipt('o1');
  await assertSucceeds(change('alice', 'o1', { status: 'cancelled' }));
  await assertFails(
    change('owner', 'o1', { status: 'confirmed', payment: { state: 'received' } }),
  );
});

test('updatedAt must be the request time', async () => {
  await seedOrder('o1');
  await assertFails(
    updateDoc(doc(as('alice'), 'orders/o1'), {
      status: 'cancelled',
      updatedAt: Timestamp.fromMillis(0),
    }),
  );
  await assertFails(updateDoc(doc(as('alice'), 'orders/o1'), { status: 'cancelled' }));
});

test('owner cannot change the total along with the status', async () => {
  await seedOrder('o1', { status: 'confirmed', payment: { state: 'received' } });
  await assertFails(change('owner', 'o1', { status: 'preparing', total: 1 }));
  await assertFails(change('owner', 'o1', { status: 'preparing', storeId: 'west-side' }));
  await assertSucceeds(change('owner', 'o1', { status: 'preparing' }));
});

test('owner pauses the store and sets GCash; a customer cannot; bad GCash refused', async () => {
  const store = (uid) => doc(as(uid), 'stores/drip-and-co');
  const gcash = {
    qr: { id: 'qr1', w: 600, h: 600, alt: 'GCash QR for Drip & Co' },
    number: '09171234567',
    name: 'Juan D.',
  };
  await assertFails(updateDoc(store('alice'), { paused: true, updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(store('other'), { paused: true, updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(store('owner'), { paused: 'yes', updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(store('owner'), { paused: true, updatedAt: serverTimestamp() }));

  await assertFails(updateDoc(store('alice'), { gcash, updatedAt: serverTimestamp() }));
  await assertFails(
    updateDoc(store('owner'), { gcash: { ...gcash, number: '0917' }, updatedAt: serverTimestamp() }),
  );
  await assertFails(
    updateDoc(store('owner'), { gcash: { ...gcash, extra: 1 }, updatedAt: serverTimestamp() }),
  );
  await assertFails(
    updateDoc(store('owner'), { gcash: { ...gcash, name: '' }, updatedAt: serverTimestamp() }),
  );
  await assertSucceeds(updateDoc(store('owner'), { gcash, updatedAt: serverTimestamp() }));
});

test("owner can't change what stays with QuickServe: list position, tile, or another store", async () => {
  const store = (uid, id = 'drip-and-co') => doc(as(uid), 'stores', id);
  await assertFails(updateDoc(store('owner'), { order: 1, updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(store('owner'), { tile: 'navy', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(store('owner', 'west-side'), { paused: true, updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(store('owner'), { prepMinutes: 20, leadDays: 1, updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(store('owner'), { prepMinutes: 0, updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(store('owner'), { leadDays: 31, updatedAt: serverTimestamp() }));
});

test("a profile: only its own person, and only with that account's email", async () => {
  const profile = (uid, id = uid) => doc(env.authenticatedContext(uid, { email: `${uid}@example.com` }).firestore(), 'users', id);
  await assertSucceeds(setDoc(profile('alice'), {
    name: 'Ana', email: 'alice@example.com', phone: '09171234567', createdAt: serverTimestamp(),
  }));
  await assertFails(getDoc(profile('bob', 'alice')));
  await assertFails(setDoc(profile('bob', 'alice'), { name: 'Not Ana' }, { merge: true }));
  await assertFails(setDoc(profile('alice'), { email: 'someone@else.com' }, { merge: true }));
  await assertFails(setDoc(profile('alice'), { admin: true }, { merge: true }));
  await assertSucceeds(setDoc(profile('alice'), { phone: '09181112222' }, { merge: true }));
});

test('owner switches a menu item off', async () => {
  const item = (uid) => doc(as(uid), 'stores/drip-and-co/menu/latte');
  await assertFails(updateDoc(item('alice'), { available: false, updatedAt: serverTimestamp() }));
  await assertSucceeds(
    updateDoc(item('owner'), { available: false, updatedAt: serverTimestamp() }),
  );
});

test('push collections are server-only', async () => {
  const me = env.authenticatedContext('cus').firestore();
  await assertFails(getDoc(doc(me, 'pushDevices/abc')));
  await assertFails(setDoc(doc(me, 'pushDevices/abc'), { uid: 'cus', token: 't', platform: 'android' }));
  await assertFails(getDocs(query(collection(me, 'pushDevices'), where('uid', '==', 'cus'))));
  await assertFails(updateDoc(doc(me, 'pushDevices/abc'), { uid: 'cus' }));
  await assertFails(deleteDoc(doc(me, 'pushDevices/abc')));
  await assertFails(setDoc(doc(me, 'pushSent/x'), {}));
  await assertFails(getDoc(doc(me, 'pushSent/x')));
  await assertFails(getDocs(collection(me, 'pushSent')));
});

test('invite claim: a valid code works; expired or used refused', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const invite = (expiresAt, usedBy = null) => ({
      storeId: 'drip-and-co',
      createdBy: 'admin1',
      createdAt: Timestamp.now(),
      expiresAt,
      usedBy,
    });
    await setDoc(doc(db, 'invites/ABCD2345'), invite(Timestamp.fromMillis(Date.now() + 7 * DAY)));
    await setDoc(doc(db, 'invites/EXPD2345'), invite(Timestamp.fromMillis(Date.now() - DAY)));
    await setDoc(
      doc(db, 'invites/USED2345'),
      invite(Timestamp.fromMillis(Date.now() + 7 * DAY), 'bob'),
    );
  });
  const claim = (uid, code) => {
    const db = as(uid);
    const batch = writeBatch(db);
    batch.set(doc(db, 'members', `drip-and-co_${uid}`), {
      storeId: 'drip-and-co',
      uid,
      role: 'owner',
      inviteCode: code,
      createdAt: serverTimestamp(),
    });
    batch.update(doc(db, 'invites', code), { usedBy: uid, usedAt: serverTimestamp() });
    return batch.commit();
  };
  await assertSucceeds(getDoc(doc(as('alice'), 'invites/ABCD2345')));
  await assertFails(claim('alice', 'EXPD2345'));
  await assertFails(claim('alice', 'USED2345'));
  await assertSucceeds(claim('alice', 'ABCD2345'));
  await assertFails(claim('bob', 'ABCD2345'));
});

test('part-1 order (no payment field): customer can send proof', async () => {
  await seedOrder('old1', { payment: undefined, updatedAt: undefined });
  await assertSucceeds(
    setDoc(doc(as('alice'), 'orders/old1/files/receipt'), receipt()),
  );
  await assertSucceeds(change('alice', 'old1', { payment: { state: 'checking' } }));
});

// ---- Chat ----
// Open while the order is confirmed, preparing or ready. Each message moves
// the order's chat counts in the same write; reading sets your own to 0.

/** One message from [uid] as [from], moving the counts it must move and
 *  naming itself as the order's last message ([last]; null leaves it out). */
function sendChat(uid, orderId, id, from, text, { count = 0, unread = 0, extra = {}, last = id } = {}) {
  const db = as(uid);
  const batch = writeBatch(db);
  batch.set(doc(db, 'orders', orderId, 'messages', id),
    { from, uid, text, createdAt: serverTimestamp(), ...extra });
  batch.update(doc(db, 'orders', orderId), {
    'chat.count': count + 1,
    [from === 'customer' ? 'chat.storeUnread' : 'chat.customerUnread']: unread + 1,
    ...(last === null ? {} : { 'chat.last': last }),
  });
  return batch.commit();
}

/** An order the store has taken on, at [status]. */
const paidAt = (status, extra = {}) => ({ status, payment: { state: 'received' }, ...extra });

test('chat: customer and owner send while confirmed, preparing or ready', async () => {
  for (const status of ['confirmed', 'preparing', 'ready']) {
    await seedOrder(status, paidAt(status));
    await assertSucceeds(sendChat('alice', status, 'm1', 'customer', 'On my way'));
    await assertSucceeds(sendChat('owner', status, 'm2', 'store', 'Almost ready', { count: 1 }));
  }
});

test('chat: refused while sent, and after pickup, decline or cancel', async () => {
  for (const status of ['sent', 'pickedUp', 'declined', 'cancelled']) {
    await seedOrder(status, { status });
    await assertFails(sendChat('alice', status, 'm1', 'customer', 'Hi'));
    await assertFails(sendChat('owner', status, 'm1', 'store', 'Hi'));
  }
});

test('chat: refused from another customer, another store, or the wrong side', async () => {
  await seedOrder('o1', paidAt('ready'));
  await assertFails(sendChat('bob', 'o1', 'm1', 'customer', 'Hi'));
  await assertFails(sendChat('other', 'o1', 'm1', 'store', 'Hi'));
  await assertFails(sendChat('alice', 'o1', 'm1', 'store', 'Hi'));
  await assertFails(sendChat('owner', 'o1', 'm1', 'customer', 'Hi'));
  await assertFails(sendChat('alice', 'o1', 'm1', 'customer', 'Hi', { extra: { uid: 'bob' } }));
});

test('chat: a message must move the counts by one, in the same write', async () => {
  await seedOrder('o1', paidAt('ready'));
  await assertFails(setDoc(doc(as('alice'), 'orders/o1/messages/m1'),
    { from: 'customer', uid: 'alice', text: 'Hi', createdAt: serverTimestamp() }));
  const db = as('alice');
  const wrong = writeBatch(db);
  wrong.set(doc(db, 'orders/o1/messages/m1'),
    { from: 'customer', uid: 'alice', text: 'Hi', createdAt: serverTimestamp() });
  wrong.update(doc(db, 'orders/o1'), { 'chat.count': 1, 'chat.customerUnread': 1 });
  await assertFails(wrong.commit());
  await assertFails(sendChat('alice', 'o1', 'm1', 'customer', 'Hi', { count: 1 })); // count 0 → 2
});

test('chat: the counts move only with the one message they name', async () => {
  await seedOrder('o1', paidAt('ready'));
  const db = as('alice');
  const message = { from: 'customer', uid: 'alice', text: 'Hi', createdAt: serverTimestamp() };
  // Counts moved with no message.
  await assertFails(updateDoc(doc(db, 'orders/o1'),
    { 'chat.count': 1, 'chat.storeUnread': 1, 'chat.last': 'm1' }));
  // A message the order doesn't name, or names nothing.
  await assertFails(sendChat('alice', 'o1', 'm1', 'customer', 'Hi', { last: 'm9' }));
  await assertFails(sendChat('alice', 'o1', 'm1', 'customer', 'Hi', { last: null }));
  await assertSucceeds(sendChat('alice', 'o1', 'm1', 'customer', 'Hi'));
  // Counts moved again, naming a message that is already there.
  await assertFails(updateDoc(doc(db, 'orders/o1'),
    { 'chat.count': 2, 'chat.storeUnread': 2, 'chat.last': 'm1' }));
  // Two messages, counted once.
  const two = writeBatch(db);
  two.set(doc(db, 'orders/o1/messages/m2'), message);
  two.set(doc(db, 'orders/o1/messages/m3'), message);
  two.update(doc(db, 'orders/o1'), { 'chat.count': 2, 'chat.storeUnread': 2, 'chat.last': 'm3' });
  await assertFails(two.commit());
});

test('chat: text 1-500 characters; 250 emoji (500 UTF-16 units) accepted; nothing extra', async () => {
  await seedOrder('o1', paidAt('ready'));
  await assertFails(sendChat('alice', 'o1', 'm1', 'customer', ''));
  await assertFails(sendChat('alice', 'o1', 'm1', 'customer', 'a'.repeat(501)));
  await assertFails(sendChat('alice', 'o1', 'm1', 'customer', 'Hi', { extra: { photo: 'x' } }));
  await assertFails(sendChat('alice', 'o1', 'm1', 'customer', 'Hi', { extra: { createdAt: Timestamp.now() } }));
  await assertSucceeds(sendChat('alice', 'o1', 'm1', 'customer', '😀'.repeat(250)));
  await assertSucceeds(sendChat('alice', 'o1', 'm2', 'customer', 'a'.repeat(500), { count: 1, unread: 1 }));
});

test('chat: messages are never changed or deleted', async () => {
  await seedOrder('o1', paidAt('ready'));
  await assertSucceeds(sendChat('alice', 'o1', 'm1', 'customer', 'Hi'));
  for (const uid of ['alice', 'owner']) {
    await assertFails(updateDoc(doc(as(uid), 'orders/o1/messages/m1'), { text: 'Bye' }));
    await assertFails(deleteDoc(doc(as(uid), 'orders/o1/messages/m1')));
  }
});

test('chat: customer and owner read messages, also after pickup; others cannot', async () => {
  await seedOrder('o1', paidAt('ready'));
  await assertSucceeds(sendChat('alice', 'o1', 'm1', 'customer', 'Hi'));
  await env.withSecurityRulesDisabled((ctx) =>
    updateDoc(doc(ctx.firestore(), 'orders/o1'), { status: 'pickedUp' }));
  const newest = (uid) =>
    query(collection(as(uid), 'orders/o1/messages'), orderBy('createdAt', 'desc'), limit(200));
  await assertSucceeds(getDocs(newest('alice')));
  await assertSucceeds(getDocs(newest('owner')));
  await assertFails(getDocs(newest('bob')));
  await assertFails(getDocs(newest('other')));
  // The send first checks whether its id was already saved.
  await assertSucceeds(getDoc(doc(as('alice'), 'orders/o1/messages/not-yet')));
});

test('chat: read marks set your own count to 0 in any status; never the other side', async () => {
  await seedOrder('o1', paidAt('pickedUp', { chat: { count: 3, customerUnread: 2, storeUnread: 1 } }));
  await assertFails(updateDoc(doc(as('owner'), 'orders/o1'), { 'chat.customerUnread': 0 }));
  await assertFails(updateDoc(doc(as('alice'), 'orders/o1'), { 'chat.storeUnread': 0 }));
  await assertSucceeds(updateDoc(doc(as('alice'), 'orders/o1'), { 'chat.customerUnread': 0 }));
  await assertSucceeds(updateDoc(doc(as('owner'), 'orders/o1'), { 'chat.storeUnread': 0 }));
});

test('chat: a read mark that saw an older message count is refused', async () => {
  await seedOrder('o1', paidAt('ready', { chat: { count: 3, customerUnread: 1, storeUnread: 1 } }));
  await assertFails(updateDoc(doc(as('alice'), 'orders/o1'), { 'chat.customerUnread': 0, 'chat.count': 2 }));
  await assertFails(updateDoc(doc(as('owner'), 'orders/o1'), { 'chat.storeUnread': 0, 'chat.count': 2 }));
  await assertSucceeds(updateDoc(doc(as('alice'), 'orders/o1'), { 'chat.customerUnread': 0, 'chat.count': 3 }));
  await assertSucceeds(updateDoc(doc(as('owner'), 'orders/o1'), { 'chat.storeUnread': 0, 'chat.count': 3 }));
});

test("chat changes can't stamp updatedAt or touch anything else", async () => {
  await seedOrder('o1', paidAt('ready', { chat: { count: 1, customerUnread: 1, storeUnread: 0 } }));
  await assertFails(updateDoc(doc(as('alice'), 'orders/o1'),
    { 'chat.customerUnread': 0, updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(as('owner'), 'orders/o1'),
    { 'chat.storeUnread': 0, status: 'pickedUp' }));
  await assertFails(updateDoc(doc(as('alice'), 'orders/o1'), { 'chat.extra': 1 }));
});

/**
 * A message sent as the apps send it (the website's sendChat, the app's
 * sendMessage): one transaction that reads the message, then the order, and
 * writes both only while the chat is open. 'sent', 'saved' (this id is
 * already there) or 'closed'.
 */
function sendLikeTheApps(uid, orderId, id, from, text) {
  const db = as(uid);
  const messageRef = doc(db, 'orders', orderId, 'messages', id);
  const orderRef = doc(db, 'orders', orderId);
  return runTransaction(db, async (tx) => {
    const saved = await tx.get(messageRef);
    const snap = await tx.get(orderRef);
    if (saved.exists()) return 'saved';
    const order = orderOf(snap.id, snap.data());
    if (!chatOpen(order)) return 'closed';
    tx.set(messageRef, { from, uid, text, createdAt: serverTimestamp() });
    tx.update(orderRef, chatBump(order, from, id));
    return 'sent';
  });
}

test('chat: sent as the apps send it; a retry of the same message and a closed chat write nothing', async () => {
  await seedOrder('o1', paidAt('preparing'));
  await seedOrder('o2', paidAt('pickedUp'));
  assert.equal(await assertSucceeds(sendLikeTheApps('alice', 'o1', 'm1', 'customer', 'On my way')), 'sent');
  assert.equal(await assertSucceeds(sendLikeTheApps('alice', 'o1', 'm1', 'customer', 'On my way')), 'saved');
  assert.equal(await assertSucceeds(sendLikeTheApps('owner', 'o1', 'm2', 'store', 'Almost ready')), 'sent');
  assert.equal(await assertSucceeds(sendLikeTheApps('owner', 'o2', 'm1', 'store', 'Hi')), 'closed');
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    assert.deepEqual((await getDoc(doc(db, 'orders/o1'))).data().chat,
      { count: 2, customerUnread: 1, storeUnread: 1, last: 'm2' });
    assert.equal((await getDocs(collection(db, 'orders/o1/messages'))).size, 2);
    assert.equal((await getDocs(collection(db, 'orders/o2/messages'))).size, 0);
  });
});
