# Order Chat Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A chat on each order between the customer and the store, open while the order is Payment confirmed, Preparing or Ready for pickup, in the app (customer and store sides) and on the store website.

**Architecture:**
- **Messages** live in `orders/{orderId}/messages/{messageId}`.
- **Unread counters** live on the order (`chat: {count, customerUnread, storeUnread}`). Every screen that already streams orders (Home, the Orders tab, both store boards) therefore gets the counts without new listeners.
- **Sending** is one transaction that re-reads the order, writes the message and moves the counters.
- **The rules** refuse messages outside the open steps and require each message to move the counters.
- **The app** gets one chat screen, used by both sides. **The website** gets a chat section inside its order panel.

**Tech Stack:**
- **App:** Flutter 3.50.1 with cloud_firestore 7.2.
- **Website:** plain ES modules with Firebase JS SDK 11.10.0.
- **Rules:** tested with `@firebase/rules-unit-testing` on the Firestore emulator (Java 21, installed).
- **Test runners:** `flutter test` for the app, `node --test` for the website.

**Spec:** `docs/superpowers/specs/2026-12-17-order-chat-design.md`

## Global Constraints

- **When the chat is open:** only while the status is `confirmed`, `preparing` or `ready` (`chatStatuses` in Dart, `CHAT_OPEN` in JS).
- **Message document:** exactly `{from: 'customer' | 'store', uid, text, createdAt}`, where `createdAt` is the server's time.
- **Order counters:** `chat: {count, customerUnread, storeUnread}`.
  - Each is an int. A missing map or key reads as 0.
  - Writes use dotted field paths (`'chat.count'`), so only the named keys change.
- **Chat writes never touch** `status`, `payment`, `updatedAt` or any other order field.
- **Text:** trimmed, 1–500 UTF-16 code units (`maxChatLength` / `MAX_CHAT` = 500). Longer text can't be sent (Send is off); it is never cut.
- **Sending:** every send is a transaction with a 15-second limit, so nothing is queued offline. Trying again reuses the message id.
- **Words** (identical in the app and on the website):
  - **Buttons:**
    - `'Chat with {name}'` while the chat is open.
    - `'See chat'` once it's closed and had messages.
    - On the store side, `{name}` is the customer's name, trimmed, or `'the customer'` when it's blank.
  - **Send states:** `'Sending…'`, `'Not sent. Tap to try again.'`, `'Not sent: this chat has closed.'`
  - **Unread:** `'1 new message'`, `'{n} new messages'`.
  - **Empty chat:** `'No messages yet. Write one below.'`
  - **Load error:** `"Couldn't load the chat. Check your connection."` with `'Try again'`.
  - **Closed lines:**
    - pickedUp: `'This chat closed when the order was picked up.'`
    - declined: `'This chat closed when the order was declined.'`
    - cancelled: `'This chat closed when the order was cancelled.'`
    - sent: `'This chat opens once the payment is confirmed.'`
  - **Quick replies:**
    - Customer: `'On my way'`, `"I'm here"`, `'Running late'`.
    - Store: `'Almost ready'`, `'Running a little late'`, `'One item is sold out. Is a swap okay?'`.
    - A quick reply sends at once.
  - **Input:** the hint is `'Message'`; the send button is labelled `'Send'`.
- **Message times:** `pickupShort(sentAt, now)` in Manila time: "2:41 PM" today, else "Mon 14 Dec · 2:41 PM". It exists in `lib/order/pickup.dart` and in `Products/js/lib/orders.js`.
- **Asking first:** nothing outward-facing (deploys, pushes, the APK) happens without asking the user (Task 10).

## Review Focus

1. **A message sent just as the store taps Picked up.**
   - The transaction re-reads the order and writes nothing.
   - The bubble says "Not sent: this chat has closed." and offers no retry.
   - Test: Task 4, `a message sent as the chat closes says so and offers no retry`.
2. **A send that got through but whose answer was lost.**
   - "Not sent. Tap to try again." shows. The retry finds the id already saved and writes nothing.
   - Result: one message, and the counters move once.
   - Tests: Task 3, `a retry of a saved message writes nothing`; Task 4, `a lost answer, then Tap to try again, shows the message once`.
3. **Chat activity must not move the order.**
   - A message or a read mark leaves `updatedAt`, `status` and `payment` alone.
   - So Home's 24-hour declined card, "Done today" and the "This order changed…" check behave as before.
   - Tests:
     - Task 3: `sending and reading leave updatedAt alone`, `a status change after a message still goes through`.
     - Task 1: `chat changes can't stamp updatedAt or touch anything else`.
4. **The website's order panel redraws on every order change, and every message changes the order's counters.**
   - The owner's half-typed reply, its focus and the chat's scroll position must survive the redraw.
   - Handled in Task 8: the chat is one persistent element outside what `render()` replaces, checked by hand in Task 10.
5. **A read mark that keeps failing** (offline or refused).
   - The chat screen must not loop writes. It marks once per new message, remembering the `chatCount` it last marked.
   - Test: Task 4, `a failing read mark is tried once per new message`.

---

### Task 1: Database rules and index for the chat

**Files:**
- Modify: `firestore.rules` (orders section)
- Modify: `firestore.indexes.json`
- Test: `rules-test/orders.test.mjs` (new tests at the end; header comment gains "chat")
- Modify: `rules-test/README.md` (the list of what's covered gains **Chat**)

**Interfaces:**
- Produces what the server accepts (Tasks 3 and 8 write exactly this):
  - **A send:** one transaction or batch that sets `orders/{o}/messages/{m}` to `{from, uid, text, createdAt: serverTimestamp()}` and updates `orders/{o}`:
    - customer: `{'chat.count': count + 1, 'chat.storeUnread': storeUnread + 1}`
    - store: `{'chat.count': count + 1, 'chat.customerUnread': customerUnread + 1}`
    - only while the status is `confirmed`, `preparing` or `ready`.
  - **A read mark:** `update orders/{o}` with `{'chat.customerUnread': 0}` (customer) or `{'chat.storeUnread': 0}` (store), in any status.
  - **Messages:** `get` and `list` by the order's customer or its store's owners, in any status, including a `get` of an id not yet written (the send's existence check). Never updated or deleted.
  - **Index:** `messages` (collection scope), `createdAt` descending. The screens ask for the newest 200.

- [ ] **Step 1: Write the failing tests** at the end of `rules-test/orders.test.mjs` (add `deleteDoc` to the imports):

```js
// ---- Chat ----
/** One message from [uid] as [from], moving the counts it must move. */
function sendChat(uid, orderId, id, from, text, { count = 0, unread = 0, extra = {} } = {}) {
  const db = as(uid);
  const batch = writeBatch(db);
  batch.set(doc(db, 'orders', orderId, 'messages', id),
    { from, uid, text, createdAt: serverTimestamp(), ...extra });
  batch.update(doc(db, 'orders', orderId), {
    'chat.count': count + 1,
    [from === 'customer' ? 'chat.storeUnread' : 'chat.customerUnread']: unread + 1,
  });
  return batch.commit();
}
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
  wrong.set(doc(db, 'orders/o1/messages/m1'), { from: 'customer', uid: 'alice', text: 'Hi', createdAt: serverTimestamp() });
  wrong.update(doc(db, 'orders/o1'), { 'chat.count': 1, 'chat.customerUnread': 1 });
  await assertFails(wrong.commit());
  await assertFails(sendChat('alice', 'o1', 'm1', 'customer', 'Hi', { count: 1 })); // count 0 → 2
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
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(), 'orders/o1'), { status: 'pickedUp' }));
  const newest = (uid) => query(collection(as(uid), 'orders/o1/messages'), orderBy('createdAt', 'desc'), limit(200));
  await assertSucceeds(getDocs(newest('alice')));
  await assertSucceeds(getDocs(newest('owner')));
  await assertFails(getDocs(newest('bob')));
  await assertFails(getDocs(newest('other')));
  await assertSucceeds(getDoc(doc(as('alice'), 'orders/o1/messages/not-yet'))); // the send's check
});

test('chat: read marks set your own count to 0 in any status; never the other side', async () => {
  await seedOrder('o1', paidAt('pickedUp', { chat: { count: 3, customerUnread: 2, storeUnread: 1 } }));
  await assertFails(updateDoc(doc(as('owner'), 'orders/o1'), { 'chat.customerUnread': 0 }));
  await assertFails(updateDoc(doc(as('alice'), 'orders/o1'), { 'chat.storeUnread': 0 }));
  await assertSucceeds(updateDoc(doc(as('alice'), 'orders/o1'), { 'chat.customerUnread': 0 }));
  await assertSucceeds(updateDoc(doc(as('owner'), 'orders/o1'), { 'chat.storeUnread': 0 }));
});

test("chat changes can't stamp updatedAt or touch anything else", async () => {
  await seedOrder('o1', paidAt('ready', { chat: { count: 1, customerUnread: 1, storeUnread: 0 } }));
  await assertFails(updateDoc(doc(as('alice'), 'orders/o1'), { 'chat.customerUnread': 0, updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(as('owner'), 'orders/o1'), { 'chat.storeUnread': 0, status: 'pickedUp' }));
  await assertFails(updateDoc(doc(as('alice'), 'orders/o1'), { 'chat.extra': 1 }));
});
```

- [ ] **Step 2: Run the tests and see them fail**
  - Run from the project folder, in Git Bash:
    ```
    npx --yes firebase-tools@14 emulators:exec --only firestore --project demo-quickserve "node --test rules-test/orders.test.mjs"
    ```
  - Expected: the chat tests FAIL (every send refused, no chat rules yet). Every older test still PASSes.

- [ ] **Step 3: Add the chat rules to `firestore.rules`**
  - Put these functions after `declines()`, and add `|| chatCounts()` to the orders `allow update`:

```
// ---- Chat ----
// Open while the store has taken the order on and the customer hasn't
// collected it. Messages live in orders/{id}/messages; the order carries
// chat: {count, customerUnread, storeUnread}. Chat writes are never stamped.
function chatOpen(status) {
  return status in ['confirmed', 'preparing', 'ready'];
}

function chatOf(d) {
  return d.get('chat', {});
}

function bumped(before, after, key) {
  return after.get(key, 0) == before.get(key, 0) + 1;
}

// A message moves count and the other side's unread by one (while open);
// a read mark sets your own unread to 0 (any time).
function chatCounts() {
  let before = chatOf(resource.data);
  let after = chatOf(request.resource.data);
  let keys = after.diff(before).affectedKeys();
  return changedKeys().hasOnly(['chat'])
    && after.keys().hasOnly(['count', 'customerUnread', 'storeUnread'])
    && ((isCustomer()
          && ((keys.hasOnly(['customerUnread']) && after.customerUnread == 0)
              || (keys.hasOnly(['count', 'storeUnread']) && chatOpen(resource.data.status)
                  && bumped(before, after, 'count') && bumped(before, after, 'storeUnread'))))
        || (isStore()
          && ((keys.hasOnly(['storeUnread']) && after.storeUnread == 0)
              || (keys.hasOnly(['count', 'customerUnread']) && chatOpen(resource.data.status)
                  && bumped(before, after, 'count') && bumped(before, after, 'customerUnread')))));
}
```

  - Inside `match /orders/{orderId}`, next to `files`:

```
// The chat: written while open, by the customer as 'customer' or an owner
// as 'store', moving the order's counts in the same write. Read by both
// for good. Never changed or deleted.
match /messages/{messageId} {
  function order() {
    return get(/databases/$(database)/documents/orders/$(orderId)).data;
  }
  function counted(key) {
    return chatOf(getAfter(/databases/$(database)/documents/orders/$(orderId)).data).get(key, 0)
      == chatOf(order()).get(key, 0) + 1;
  }
  allow get, list: if signedIn()
    && (order().uid == request.auth.uid || isMember(order().storeId));
  allow create: if signedIn()
    && chatOpen(order().status)
    && request.resource.data.keys().hasOnly(['from', 'uid', 'text', 'createdAt'])
    && request.resource.data.uid == request.auth.uid
    && request.resource.data.text is string
    && request.resource.data.text.size() > 0
    && request.resource.data.text.size() <= 500
    && request.resource.data.createdAt == request.time
    && counted('count')
    && ((request.resource.data.from == 'customer'
          && order().uid == request.auth.uid && counted('storeUnread'))
        || (request.resource.data.from == 'store'
          && isMember(order().storeId) && counted('customerUnread')));
}
```

- [ ] **Step 4: Add the index to `firestore.indexes.json`** (after the members index):

```json
{
  "collectionGroup": "messages",
  "queryScope": "COLLECTION",
  "density": "SPARSE_ANY",
  "multikey": false,
  "fields": [{ "fieldPath": "createdAt", "order": "DESCENDING" }]
}
```

- [ ] **Step 5: Run the tests again.** Same command as Step 2. Expected: every test passes, old and new.

- [ ] **Step 6: Commit**

```bash
git add -- firestore.rules firestore.indexes.json rules-test/orders.test.mjs rules-test/README.md
git commit -m "Rules: a chat on each order, open from payment confirmed to pickup" -- firestore.rules firestore.indexes.json rules-test/orders.test.mjs rules-test/README.md
```

---

### Task 2: The chat's data and words in the app

**Files:**
- Modify: `lib/order/order_record.dart`
- Create: `lib/order/chat_message.dart`
- Modify: `test/support/sample_orders.dart` (`sampleOrder` gains `Map<String, Object?>? chat`, written as `'chat': ?chat`)
- Test: `test/chat_message_test.dart`

**Interfaces:**
- Produces in `order_record.dart`:
  - `const chatStatuses = {OrderStatus.confirmed, OrderStatus.preparing, OrderStatus.ready};`
  - New `OrderRecord` fields `final int chatCount`, `customerUnread`, `storeUnread`, read from the `chat` map. A missing or non-int value, or a negative one, reads as 0.
  - New getters:
    - `bool get chatOpen` (the status is in `chatStatuses`)
    - `bool get hasChat` (`chatOpen || chatCount > 0`)
- Produces in `chat_message.dart` (imports `order_record.dart`, never the other way round):
  - `enum ChatSide { customer, store }`
  - `@immutable class ChatMessage({required String id, required ChatSide from, required String uid, required String text, DateTime? sentAt})`
    - `factory ChatMessage.fromMap(String id, Map<String, dynamic> data)` never throws.
    - A `from` other than `'store'` reads as customer, non-string text as `''`, and `createdAt` (a Timestamp) as UTC `sentAt`.
  - Constants:
    - `maxChatLength = 500`
    - `chatNotSentMessage`, `chatClosedMessage`, `sendingLabel`, `chatEmptyText`, `chatLoadErrorText`
    - `customerQuickReplies`, `storeQuickReplies` (List<String>)
    - All values come from Global Constraints.
  - `String? chatText(String raw)`: trimmed. Null when empty, or longer than `maxChatLength` UTF-16 units.
  - `String unreadLabel(int n)`
  - `String closedChatLine(OrderStatus status)`: returns `''` for an open status.
  - `int unreadFor(OrderRecord order, ChatSide side)`
  - `String chatPartner(OrderRecord order, ChatSide side)`: the store's name for the customer. For the store, the customer's name, trimmed, or `'the customer'` when it's blank.
  - `String chatButtonLabel(OrderRecord order, ChatSide side)`: `'Chat with ${chatPartner}'` while `chatOpen`, else `'See chat'`.
  - `Map<String, Object> chatBump(OrderRecord order, ChatSide from)`
  - `Map<String, Object> chatReadChange(ChatSide side)`

- [ ] **Step 1: Write the failing tests** in `test/chat_message_test.dart`:

```dart
OrderRecord _o(String status, [Map<String, Object?>? chat]) =>
    OrderRecord.fromMap('o1', sampleOrder(status: status, chat: chat));

test('an order with no chat map reads as no messages', () {
  final o = _o('confirmed');
  expect((o.chatCount, o.customerUnread, o.storeUnread), (0, 0, 0));
  expect((o.chatOpen, o.hasChat), (true, true));
});

test('counts come from the chat map; bad values read as 0', () {
  final o = _o('ready', {'count': 3, 'customerUnread': 2, 'storeUnread': 'x'});
  expect((o.chatCount, o.customerUnread, o.storeUnread), (3, 2, 0));
  expect(_o('ready', {'count': -4}).chatCount, 0);
});

test('the chat is open while confirmed, preparing or ready only', () {
  for (final s in OrderStatus.values) {
    expect(_o(s.name).chatOpen, chatStatuses.contains(s), reason: s.name);
  }
});

test('a finished order has a chat only if it had messages', () {
  expect(_o('pickedUp').hasChat, isFalse);
  expect(_o('pickedUp', {'count': 1}).hasChat, isTrue);
});

test('chatText trims; refuses blank and over 500 UTF-16 units', () {
  expect(chatText('  hi  '), 'hi');
  expect(chatText('   '), isNull);
  expect(chatText('a' * 500), hasLength(500));
  expect(chatText('a' * 501), isNull);
  expect(chatText('😀' * 250), hasLength(500));
  expect(chatText('😀' * 251), isNull);
});

test('the words', () {
  expect(unreadLabel(1), '1 new message');
  expect(unreadLabel(3), '3 new messages');
  expect(closedChatLine(OrderStatus.pickedUp), 'This chat closed when the order was picked up.');
  expect(closedChatLine(OrderStatus.declined), 'This chat closed when the order was declined.');
  expect(closedChatLine(OrderStatus.sent), 'This chat opens once the payment is confirmed.');
  expect(chatButtonLabel(_o('preparing'), ChatSide.customer), 'Chat with Drip & Co');
  expect(chatButtonLabel(_o('preparing'), ChatSide.store), 'Chat with Ana Santos');
  expect(chatButtonLabel(_o('pickedUp', {'count': 2}), ChatSide.store), 'See chat');
  final nameless = OrderRecord.fromMap('o1',
      {...sampleOrder(status: 'ready'), 'customer': {'name': '', 'phone': ''}});
  expect(chatPartner(nameless, ChatSide.store), 'the customer');
});

test("a message moves the count and the other side's unread by one", () {
  final o = _o('ready', {'count': 2, 'customerUnread': 1, 'storeUnread': 0});
  expect(chatBump(o, ChatSide.customer), {'chat.count': 3, 'chat.storeUnread': 1});
  expect(chatBump(o, ChatSide.store), {'chat.count': 3, 'chat.customerUnread': 2});
  expect(chatReadChange(ChatSide.customer), {'chat.customerUnread': 0});
  expect(chatReadChange(ChatSide.store), {'chat.storeUnread': 0});
  expect(unreadFor(o, ChatSide.customer), 1);
});

test('a message reads safely', () {
  final m = ChatMessage.fromMap('m1', {'from': 'store', 'uid': 'u', 'text': 'Hi',
      'createdAt': Timestamp.fromDate(DateTime.utc(2026, 12, 15, 6, 41))});
  expect((m.from, m.text, m.sentAt), (ChatSide.store, 'Hi', DateTime.utc(2026, 12, 15, 6, 41)));
  final odd = ChatMessage.fromMap('m2', {'from': 'robot', 'text': 3});
  expect((odd.from, odd.text, odd.sentAt), (ChatSide.customer, '', null));
});
```

- [ ] **Step 2: Run the tests and see them fail.** Run `flutter test test/chat_message_test.dart`. Expected: FAIL, compile errors (no `chat_message.dart`, no `chat` parameter).

- [ ] **Step 3: Implement** the fields and getters in `order_record.dart`, everything in `chat_message.dart`, and the `chat` parameter in `sampleOrder`.

- [ ] **Step 4: Run the tests again.**
  - Run `flutter test test/chat_message_test.dart test/order_record_test.dart`. Expected: PASS.
  - Run `flutter analyze`. Expected: no issues.

- [ ] **Step 5: Commit**: `git commit -m "App: orders carry chat counts; the chat's messages and words"` (only these files, by path).

---

### Task 3: Sending and reading messages

**Files:**
- Modify: `lib/order/order_repository.dart` (the interface, `FirestoreOrderRepository`, `UnavailableOrderRepository`)
- Modify: `test/support/fake_orders.dart`
- Test: `test/fakes_contract_test.dart` (new `group('chat', …)`)

**Interfaces:**
- Consumes (Task 2): `ChatSide`, `ChatMessage`, `chatBump`, `chatReadChange`, `chatNotSentMessage`, `chatClosedMessage`, `OrderRecord.chatOpen`.
- Produces on `OrderRepository`:
  - `String newMessageId(String orderId)`: works offline.
  - `Stream<List<ChatMessage>> watchMessages(String orderId)`:
    - Queries the newest 200: `orderBy('createdAt', descending: true).limit(200)`.
    - Hands them over oldest first.
  - `Future<void> sendMessage(String orderId, {required ChatSide from, required String uid, required String id, required String text})`:
    - Saves each id once.
    - Throws `OrderException(chatClosedMessage)` when the order isn't open for chat. Nothing is written then.
    - Throws `OrderException(chatNotSentMessage)` on any other failure, or after 15 s.
  - `Future<void> markChatRead(String orderId, ChatSide side)`: never throws; errors are logged with `debugPrint`.
- Produces on `FakeOrderRepository`:
  - Data:
    - `final messages = <String, List<ChatMessage>>{}`, each order's messages in the order they were saved (the fake's clock doesn't move, so never sort by time)
    - `final sentIds = <String>[]` (the id of every send attempt)
    - `newMessageId` gives `'m1'`, `'m2'`, …
  - Failure switches:
    - `var failSends = 0` (fail as if offline)
    - `var sendCommitThenFail = 0` (save, then report failure)
    - `Completer<void>? sendHold` (sends wait while it's set and not complete)
    - `var failMarkRead = false` (counts the call but changes nothing)
  - `var markReadCalls = 0`
  - `void otherSideSends(String orderId, ChatSide from, String text)`: the other phone sends. It saves a message stamped `clock()` and applies `chatBump`.
  - Chat changes are merged into `placed[id]['chat']` without touching `updatedAt`, then `notify()`.

- [ ] **Step 1: Write the failing tests** in `test/fakes_contract_test.dart`:

```dart
group('chat', () {
  late FakeOrderRepository orders;
  final stamped = DateTime.utc(2026, 12, 15, 3);
  setUp(() => orders = FakeOrderRepository()
    ..put('o1', sampleOrder(status: 'confirmed', payment: {'state': 'received'}, updatedAt: stamped)));
  OrderRecord o1() => OrderRecord.fromMap('o1', orders.placed['o1']!);
  Matcher failsWith(String m) => throwsA(isA<OrderException>().having((e) => e.message, 'message', m));

  test('sending and reading leave updatedAt alone', () async {
    await orders.sendMessage('o1', from: ChatSide.customer, uid: 'user1abc', id: orders.newMessageId('o1'), text: 'On my way');
    expect((o1().chatCount, o1().storeUnread, o1().customerUnread), (1, 1, 0));
    orders.otherSideSends('o1', ChatSide.store, 'Almost ready');
    await orders.markChatRead('o1', ChatSide.customer);
    expect((o1().chatCount, o1().customerUnread, o1().storeUnread), (2, 0, 1));
    expect(o1().updatedAt, stamped);
    expect([for (final m in await orders.watchMessages('o1').first) m.text], ['On my way', 'Almost ready']);
  });

  test('a retry of a saved message writes nothing', () async {
    orders.sendCommitThenFail = 1;
    await expectLater(orders.sendMessage('o1', from: ChatSide.customer, uid: 'u', id: 'm1', text: 'Hi'),
        failsWith(chatNotSentMessage));
    await orders.sendMessage('o1', from: ChatSide.customer, uid: 'u', id: 'm1', text: 'Hi');
    expect(orders.messages['o1'], hasLength(1));
    expect(o1().storeUnread, 1);
    expect(orders.sentIds, ['m1', 'm1']);
  });

  test('a closed chat refuses and writes nothing', () async {
    orders.storeSets('o1', {'status': 'pickedUp'});
    await expectLater(orders.sendMessage('o1', from: ChatSide.customer, uid: 'u', id: 'm1', text: 'Hi'),
        failsWith(chatClosedMessage));
    expect(orders.messages['o1'], isNull);
  });

  test('a status change after a message still goes through', () async {
    final seen = o1();
    orders.otherSideSends('o1', ChatSide.customer, "I'm here");
    await orders.change(seen, seen.startPreparingChange());
    expect(orders.placed['o1']!['status'], 'preparing');
  });
});
```

- [ ] **Step 2: Run the tests and see them fail.** Run `flutter test test/fakes_contract_test.dart`. Expected: FAIL, compile errors (no chat methods).

- [ ] **Step 3: Add the four methods to the interface, the fake and `UnavailableOrderRepository`.**
  - The unavailable version: a random id, `Stream.value(const [])`, a send that throws `OrderException(chatNotSentMessage)`, and a read mark that does nothing.

- [ ] **Step 4: Implement the Firestore version**, beside `change()`. Messages live at `_orders.doc(orderId).collection('messages')`.
  - **`sendMessage`:** one `runTransaction(...).timeout(timeout)`.
    1. `tx.get` the order. If it's missing, or `!OrderRecord.fromMap(...).chatOpen`, return "closed".
    2. `tx.get` the message. If it exists, return "sent".
    3. Otherwise `tx.set` the message to `{'from': from.name, 'uid': uid, 'text': text, 'createdAt': FieldValue.serverTimestamp()}`, and `tx.update` the order with `chatBump(record, from)`. Dotted keys are field paths in `update`.
    - Map "closed" to `chatClosedMessage`. Map `FirebaseException`, `TimeoutException` and `SocketException` to `chatNotSentMessage`.
  - **`markChatRead`:** `_orders.doc(orderId).update(chatReadChange(side)).timeout(timeout)`. Catch and log everything.

- [ ] **Step 5: Run the tests again.** Run `flutter test test/fakes_contract_test.dart` and `flutter analyze`. Expected: PASS, no issues.

- [ ] **Step 6: Commit**: `git commit -m "App: orders can send and read chat messages"`.

---

### Task 4: The chat screen

**Files:**
- Create: `lib/chat/order_chat_screen.dart`
- Create: `lib/chat/chat_parts.dart`
- Test: `test/order_chat_test.dart`

**Interfaces:**
- Consumes:
  - Task 2's words and helpers, and Task 3's repository methods.
  - `AccountScope.userOf(context)?.uid` (the sender's `uid`), `ClockScope.nowOf(context)`, `pickupShort`.
- Produces:
  - `OrderChatScreen({super.key, required String orderId, required ChatSide side})`: a `StatefulWidget`.
  - `ChatButton({super.key, required OrderRecord order, required ChatSide side})`:
    - Shows nothing when `!order.hasChat`.
    - Otherwise a full-width `FilledButton.tonalIcon` (min height 48), labelled `chatButtonLabel(order, side)`.
    - Its chat-bubble icon sits in a `Badge` showing `unreadFor(order, side)` when that's above 0.
    - The semantics label is the button label plus `', ${unreadLabel(n)}'` when there are unread messages.
    - A tap pushes `OrderChatScreen` in a `MaterialPageRoute`.
  - `UnreadLine(int count, {super.key})`:
    - Shows nothing at 0.
    - Otherwise an 8-pt `Brand.bun` dot and `unreadLabel(count)` in `Brand.text(14, weight: 800, color: Brand.royal)`.

**How the screen behaves** (these are the decisions; the tests pin them):

- **Streams:** it watches the order (`watchOrder`) and its messages (`watchMessages`).
- **Header:** the title is `'Chat with ${chatPartner(order, side)}'`. Under it is `'${order.code} · ${chip}'`, where the chip is `customerChip` or `storeChip` depending on the side.
- **Messages:**
  - A `ListView` with `reverse: true`, so the newest is at the bottom.
  - Mine sit right, on `Brand.navy` with white text. Theirs sit left, on `Brand.paperLight` with `Brand.ink` text. Each shows `pickupShort(sentAt, now)` under it.
- **Pending messages:**
  - They are kept in the screen's state and drawn after the saved ones, until a saved message has the same id.
  - Each shows `sendingLabel`, or its failure message.
  - A tap on `chatNotSentMessage` sends again with the same id. `chatClosedMessage` can't be tapped.
- **Empty:** with no saved or pending messages, `chatEmptyText` shows.
- **While `order.chatOpen`:**
  - The side's quick replies show as `ActionChip`s, and a tap sends at once.
  - Then a `TextField` (hint `'Message'`, 1–4 lines) and a Send `IconButton` (tooltip `'Send'`). Send is on only when `chatText(text) != null`.
  - Once the trimmed text is over 450 units, `'$n/500'` shows under the field, in the error colour past 500.
  - Sending clears the field.
- **While closed:** no chips and no field. `closedChatLine(order.status)` shows in a `Brand.skyLight` strip at the bottom.
- **Read mark:** when `unreadFor(order, side) > 0` and `order.chatCount` differs from the count last marked, call `markChatRead` once and remember `chatCount`.
- **Load failure:** if the order or the messages fail to load, show `chatLoadErrorText` with `'Try again'`, which subscribes again.

- [ ] **Step 1: Write the failing tests** in `test/order_chat_test.dart`.
  - Helper: `_openChat(tester, {status = 'preparing', chat, side = ChatSide.customer, orders})`.
  - It puts `o1` with `payment: {'state': 'received'}` and pumps `testApp(home: OrderChatScreen(orderId: 'o1', side: side), orders: …, accounts: FakeAccountRepository.signedIn())`.
  - It returns the `FakeOrderRepository`.

```dart
testWidgets('sending shows Sending…, then the message', (tester) async {
  final orders = await _openChat(tester)..sendHold = Completer<void>();
  await tester.enterText(find.byType(TextField), 'Is parking free?');
  await tester.tap(find.byTooltip('Send'));
  await tester.pump();
  expect(find.text('Sending…'), findsOneWidget);
  orders.sendHold!.complete();
  await tester.pumpAndSettle();
  expect(find.text('Sending…'), findsNothing);
  expect(find.text('Is parking free?'), findsOneWidget);
  expect(orders.messages['o1']!.single.from, ChatSide.customer);
});

testWidgets('a quick reply sends at once', …);          // tap "I'm here" → messages['o1'].single.text == "I'm here"
testWidgets('the store sees its own quick replies and sends as the store', …);
    // side: ChatSide.store → 'Almost ready' found, 'On my way' not; tap it → from == ChatSide.store, customerUnread == 1
testWidgets('a failed send keeps the words; Tap to try again sends them', …);
    // failSends = 1; send 'Hi' → 'Not sent. Tap to try again.' and 'Hi' shown; tap it → messages['o1'].single.text == 'Hi', storeUnread == 1
testWidgets('a lost answer, then Tap to try again, shows the message once', …);
    // sendCommitThenFail = 1; send 'Hi' → 'Not sent. Tap to try again.'; tap it → sentIds == ['m1', 'm1'], find.text('Hi') findsOneWidget
testWidgets('a message sent as the chat closes says so and offers no retry', …);
    // put o1 pickedUp with notify: false (the screen hasn't heard); send → 'Not sent: this chat has closed.'; tap it → sentIds.length == 1
testWidgets('the chat closes when the order is picked up; the messages stay', …);
    // otherSideSends store 'Almost ready'; storeSets pickedUp → closed line shown, find.byType(TextField) findsNothing, 'Almost ready' still shown
testWidgets('Send is off for blank text and over 500 characters', …);
    // '   ' → Send disabled; 'a' * 501 → disabled and '501/500' shown; 'a' * 500 → enabled
testWidgets('opening the chat marks it read', …);
    // chat {'count': 2, 'customerUnread': 2} → placed chat customerUnread == 0, markReadCalls == 1
testWidgets('a failing read mark is tried once per new message', …);
    // failMarkRead = true, chat {'count': 1, 'customerUnread': 1} → pump 3× → markReadCalls == 1; otherSideSends store → markReadCalls == 2
testWidgets('the chat button: none before payment, a count while open, See chat after', …);
    // ChatButton in a Scaffold: sent → no FilledButton; preparing + customerUnread 2 → 'Chat with Drip & Co' and '2';
    // pickedUp with no chat → nothing; pickedUp with count 3 → 'See chat'; tap → OrderChatScreen shown
```

- [ ] **Step 2: Run the tests and see them fail.** Run `flutter test test/order_chat_test.dart`. Expected: FAIL, compile errors.

- [ ] **Step 3: Implement** `OrderChatScreen`, `ChatButton` and `UnreadLine` as described above.

- [ ] **Step 4: Run the tests again.** Run `flutter test test/order_chat_test.dart` and `flutter analyze`. Expected: PASS, no issues.

- [ ] **Step 5: Commit**: `git commit -m "App: a chat screen for an order, for the customer and the store"`.

---

### Task 5: The customer's side

**Files:**
- Modify: `lib/orders/order_track_screen.dart`. In `_StoreBlock`, put `ChatButton(order: order, side: ChatSide.customer)` under the Get directions / Call store row, inside the same card.
- Modify: `lib/orders/active_order_cards.dart`. In `_ActiveOrderCard`, put `UnreadLine(order.customerUnread)` under the status line.
- Modify: `lib/orders/order_row.dart`. Put `UnreadLine(order.customerUnread)` under the status chip.
- Test: `test/order_track_test.dart`, `test/home_orders_test.dart`, `test/orders_tab_test.dart`

**Interfaces:**
- Consumes (Task 4): `ChatButton`, `UnreadLine`. (Task 2): `ChatSide`.

- [ ] **Step 1: Write the failing tests**, using each file's existing `_open` helper:
  - `order_track_test.dart`, `Chat with the store appears once the payment is confirmed`:
    - At `sent`: `find.text('Chat with Drip & Co')` finds nothing.
    - After `orders.storeSets('o1', {'status': 'confirmed', 'payment': {'state': 'received'}})`: it finds one.
    - A tap shows `OrderChatScreen`.
  - `order_track_test.dart`, `a finished order with messages offers See chat; one without offers nothing`.
  - `home_orders_test.dart`, `an order with a message from the store shows 1 new message`. Use `sampleOrder(status: 'preparing', payment: {'state': 'received'}, chat: {'count': 1, 'customerUnread': 1})` and expect `find.text('1 new message')` to find one.
  - `orders_tab_test.dart`, `a row shows how many new messages`. With `customerUnread: 3`, expect `'3 new messages'`.

- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/order_track_test.dart test/home_orders_test.dart test/orders_tab_test.dart`. Expected: the new tests FAIL, the old ones PASS.

- [ ] **Step 3: Add the three widgets** where the Files list says.

- [ ] **Step 4: Run them again.** Same command. Expected: PASS.

- [ ] **Step 5: Commit**: `git commit -m "App: customers chat with the store from their order"`.

---

### Task 6: The store's side in the app

**Files:**
- Modify: `lib/store_side/store_order_screen.dart`. Put `ChatButton(order: order, side: ChatSide.store)` right under `_Customer`, spaced by 12.
- Modify: `lib/store_side/orders_board.dart`:
  - `_BoardRow` gets `UnreadLine(order.storeUnread)` under the chip.
  - `_seen` becomes `Map<String, (OrderStatus, PaymentState, int)>`. A rise in `storeUnread` rings.
  - `onNeedsAction` counts `_receiptWaiting(o) || o.storeUnread > 0`.
- Modify: `lib/store_side/store_side_screen.dart`. The doc comment on `_needsAction` becomes: orders needing a look, either a receipt waiting or unread messages.
- Test: `test/orders_board_test.dart`

**Interfaces:**
- Consumes (Task 4): `ChatButton`, `UnreadLine`, `OrderChatScreen`. (Task 3): `otherSideSends`, `markChatRead`.

- [ ] **Step 1: Write the failing tests** in `test/orders_board_test.dart`, with its helpers (`_openOrder`, `_paid`):
  - `a customer's message rings and shows on the board; reading it doesn't ring`:
    - Start with o1 = `_paid('confirmed')` and `device.rings == 0`.
    - `orders.otherSideSends('o1', ChatSide.customer, 'Hi')`, then pump. Expect `rings == 1` and `'1 new message'` shown.
    - `await orders.markChatRead('o1', ChatSide.store)`, then pump. Expect `rings == 1` and `'1 new message'` gone.
  - `the Orders tab badge counts unread chats`:
    - Show `StoreSideScreen` with o1 = `_paid('preparing')` plus `chat: {'count': 1, 'storeUnread': 1}`.
    - Expect `find.descendant(of: find.byType(NavigationBar), matching: find.text('1'))` to find one.
  - `the order screen offers Chat with Ana Santos, as the store`:
    - `_openOrder(tester, 'o1')`, then tap `'Chat with Ana Santos'`.
    - Expect `tester.widget<OrderChatScreen>(find.byType(OrderChatScreen)).side` to be `ChatSide.store`.

- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/orders_board_test.dart`. Expected: the new tests FAIL.

- [ ] **Step 3: Make the changes** the Files list describes.

- [ ] **Step 4: Run them again.** Run `flutter test test/orders_board_test.dart test/side_waits_test.dart test/store_side_test.dart`. Expected: PASS.

- [ ] **Step 5: Commit**: `git commit -m "App: stores chat with customers; a new message rings"`.

---

### Task 7: The website's chat logic

**Files:**
- Modify: `Products/js/lib/orders.js`
- Create: `Products/js/lib/chat.js` (pure; no Firebase import, so `node --test` can load it)
- Test: `Products/test/orders.test.mjs`, `Products/test/chat.test.mjs` (new)

**Interfaces:**
- Produces in `orders.js`:
  - `orderOf` adds `chatCount`, `customerUnread` and `storeUnread`: whole numbers of at least 0, where missing or bad values read as 0.
  - `CHAT_OPEN = ['confirmed', 'preparing', 'ready']`
  - `chatOpen(order)`, `hasChat(order)`
  - `needsLook(order)`: a receipt waiting, or `storeUnread > 0`.
  - `shouldRing(seen, orders)` is also true when `o.storeUnread > (before.storeUnread ?? 0)`. Entries in `seen` become `{status, payment, storeUnread}`.
- Produces in `chat.js`:
  - Constants: `MAX_CHAT = 500`, `CHAT_NOT_SENT`, `CHAT_CLOSED`, `SENDING`, `CHAT_EMPTY`, `CHAT_LOAD_ERROR`, `STORE_QUICK_REPLIES`, with the Global Constraints' words.
  - `chatText(raw): string | null`
  - `messageOf(id, data): {id, from: 'customer' | 'store', uid, text, sentAt: Date | null}`
  - `unreadLabel(n)`, `closedChatLine(status)`
  - `chatPartner(order)`: the customer's name, trimmed, or `'the customer'` when it's blank.
  - `chatBump(order, from)`, `chatReadChange(side)`
  - `withPending(saved, pending)`: the saved messages, then each pending one (`{id, text, state: 'sending' | 'failed' | 'closed'}`) whose id isn't saved yet, in the order they were sent.

- [ ] **Step 1: Write the failing tests:**

```js
// test/chat.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import * as c from '../js/lib/chat.js';
import { orderOf } from '../js/lib/orders.js';

test('chatText trims; refuses blank and over 500 UTF-16 units', () => {
  assert.equal(c.chatText('  hi  '), 'hi');
  assert.equal(c.chatText('   '), null);
  assert.equal(c.chatText('a'.repeat(501)), null);
  assert.equal(c.chatText('😀'.repeat(250)).length, 500);
  assert.equal(c.chatText('😀'.repeat(251)), null);
});

test('a message reads safely', () => {
  const at = { toDate: () => new Date('2026-12-15T06:41:00Z') };
  assert.deepEqual(c.messageOf('m1', { from: 'store', uid: 'u', text: 'Hi', createdAt: at }),
    { id: 'm1', from: 'store', uid: 'u', text: 'Hi', sentAt: new Date('2026-12-15T06:41:00Z') });
  assert.deepEqual(c.messageOf('m2', { from: 'robot', text: 3 }),
    { id: 'm2', from: 'customer', uid: '', text: '', sentAt: null });
});

test('the words', () => {
  assert.equal(c.unreadLabel(1), '1 new message');
  assert.equal(c.unreadLabel(4), '4 new messages');
  assert.equal(c.closedChatLine('pickedUp'), 'This chat closed when the order was picked up.');
  assert.equal(c.chatPartner(orderOf('o1', { customer: { name: ' ' } })), 'the customer');
});

test('a store message moves count and the customer\'s unread; a read mark zeroes the store\'s', () => {
  const o = orderOf('o1', { status: 'ready', chat: { count: 2, customerUnread: 1 } });
  assert.deepEqual(c.chatBump(o, 'store'), { 'chat.count': 3, 'chat.customerUnread': 2 });
  assert.deepEqual(c.chatReadChange('store'), { 'chat.storeUnread': 0 });
});

test('pending messages show after the saved ones until saved', () => {
  const saved = [{ id: 'm1', text: 'Hi' }];
  const pending = [{ id: 'm1', text: 'Hi', state: 'sending' }, { id: 'm2', text: 'Yo', state: 'failed' }];
  assert.deepEqual(c.withPending(saved, pending).map((m) => m.id), ['m1', 'm2']);
  assert.equal(c.withPending(saved, pending)[1].state, 'failed');
});
```

  - Add to `test/orders.test.mjs`:
    - `orderOf reads chat counts; an old order has none`: `chat: {count: 2, storeUnread: 1}` gives 2 / 0 / 1; a missing map gives 0 / 0 / 0.
    - `a rise in unread messages rings; reading them does not`:
      - `shouldRing(new Map([['a', {status: 'confirmed', payment: 'received', storeUnread: 0}]]), [order('a', {status: 'confirmed', chat: {storeUnread: 1}})])` is true.
      - The same with `storeUnread` falling from 1 to 0 is false.
    - `needsLook: a receipt waiting or an unread chat`.

- [ ] **Step 2: Run the tests and see them fail.** Run `node --test` from `Products/`. Expected: the new tests FAIL (module not found, undefined exports).

- [ ] **Step 3: Implement** the additions to `orders.js` and all of `chat.js`.

- [ ] **Step 4: Run the tests again.** Run `node --test` from `Products/`. Expected: every test passes.

- [ ] **Step 5: Commit**: `git commit -m "Website: the chat's words, counts and ringing"`.

---

### Task 8: The chat in the website's order panel and board

**Files:**
- Create: `Products/js/store/chat.js`
- Modify: `Products/js/store/order-panel.js`, `Products/js/store/board.js`
- Modify: `Products/store.html` (a `#i-chat` speech-bubble symbol in the sprite, same 24×24 stroke style as `#i-phone`)
- Modify: `Products/css/store.css` (chat styles, using `css/styles.css` tokens)
- Modify: `Products/README.md` (in "Store owners", a **Chat** bullet: when it's open, that new messages ring, and that the messages stay readable after pickup)

**Interfaces:**
- Consumes:
  - Task 7's modules.
  - `withDeadline(work, ms, onLate)` from `js/lib/deadline.js`.
  - `h`, `show`, `icon` from `js/lib/dom.js`.
  - `ctx.db`, `ctx.user.uid`.
- Produces in `js/store/chat.js`:
  - `sendChat(db, orderId, {id, uid, text}, onLate): Promise<void>`
    - Uses `runTransaction`, wrapped in `withDeadline(…, 15_000, onLate)`.
    - It re-reads the order. If `!chatOpen`, it throws `Error(CHAT_CLOSED)` without writing.
    - If the message exists, it resolves; nothing more is written.
    - Otherwise it sets the message to `{from: 'store', uid, text, createdAt: serverTimestamp()}` and calls `tx.update(order, chatBump(order, 'store'))`.
    - Any other failure throws `Error(CHAT_NOT_SENT)`.
  - `mountChat(ctx, orderId): {el, update(order), stop()}`

- [ ] **Step 1: Build `mountChat`.**
  - **Messages:**
    - It listens to `query(collection(db, 'orders', orderId, 'messages'), orderBy('createdAt', 'desc'), limit(200))` and shows the messages oldest first, through `withPending`.
    - The list has `role="log"` and `aria-live="polite"`.
  - **Composer:**
    - `STORE_QUICK_REPLIES` as buttons, which send at once.
    - `<textarea maxlength="500" rows="2" aria-label="Message">`: Enter sends, Shift+Enter adds a line.
    - A Send button with `aria-label="Send"`.
  - **Closed:** with `!chatOpen(order)`, the composer is replaced by `closedChatLine(order.status)`.
  - **Read mark:** while mounted, whenever `order.storeUnread > 0` and `order.chatCount` differs from the count last marked, call `updateDoc(orderRef, chatReadChange('store'))` once.
  - **Scrolling:** when a message arrives and the list was within 40 px of the bottom, scroll to the newest.
  - **Failures:**
    - A failed bubble shows its message.
    - A tap on `CHAT_NOT_SENT` sends again with the same id.
    - A late success (`onLate(true)`) clears the failure.
  - **Load error:** show `CHAT_LOAD_ERROR` with Try again.

- [ ] **Step 2: Make the chat survive the panel's redraws** in `order-panel.js`.
  - The body becomes three persistent containers: `[top, chatSlot, rest]`.
  - `render()` replaces only `top` (chip, reason, refund note, customer) and `rest` (pickup, items, payment box).
  - The first time `hasChat(order)` is true, `mountChat` goes into `chatSlot`, under the heading `Chat with ${chatPartner(order)}`.
  - Every `render()` calls `chat.update(order)`, and `close()` calls `chat.stop()`.

- [ ] **Step 3: Update the board** in `board.js`.
  - `seen` entries include `storeUnread`.
  - A card with `storeUnread > 0` shows `h('span', {class: 'order-card__unread'}, unreadLabel(n))`.
  - `setTitle` and `#tab-orders-count` count `needsLook`.

- [ ] **Step 4: Run the tests and the page.**
  - Run `node --test` from `Products/`. Expected: PASS, including `store.html never loads firebase-config.js`.
  - Then run `node tools/serve.mjs` and open http://localhost:5173/store. Expected: the page loads with no console errors. The real chat check waits for the rules to be live (Task 10).

- [ ] **Step 5: Commit**: `git commit -m "Website: store owners chat with customers in the order panel"`.

---

### Task 9: Screens and the full check

**Files:**
- Modify: `tool/screens_test.dart`. Add renders:
  - `37_chat_customer`: preparing, three messages (customer, store, customer), plus one `Sending…`.
  - `38_chat_store_closed`: picked up, store side.
  - `39_board_unread`: a confirmed order with 2 unread.

- [ ] **Step 1: Add the three renders**, using the file's `_show` and `_shoot` helpers.

- [ ] **Step 2: Render the screens.** Run `flutter test tool/screens_test.dart --update-goldens`. Expected: PASS, and three new PNGs in `design/screens/`.

- [ ] **Step 3: Look at each new PNG** and check:
  - Bubbles sit on the correct sides.
  - The quick replies wrap with nothing cut off.
  - The closed line is readable.
  - Nothing overflows at 360 pt wide.
  - Fix anything wrong and render again.

- [ ] **Step 4: Run every suite.** Expected: all pass, and analyze reports no issues.
  - `flutter analyze`
  - `flutter test`
  - `node --test` from `Products/`
  - the Task 1 rules command

- [ ] **Step 5: Commit**: `git commit -m "App: screenshots of the order chat"` (the test file and the three PNGs, by path).

---

### Task 10: Release (ask the user before each step)

- [ ] **Step 1: Deploy the rules and index.**
  - Ask: "Deploy the new database rules and index to the live database?"
  - On yes, run `npx firebase-tools deploy --only firestore` from the project folder. Expected: `Deploy complete!`
  - The rules go first: the new app and page can't send until the rules are live. Old app builds keep working.
- [ ] **Step 2: Check it by hand**, with a customer on a phone (`flutter run`) and an owner on http://localhost:5173/store:
  1. Place and pay an order. Before "Payment received", the customer has no chat button.
  2. Confirm the payment. "Chat with {store}" appears.
  3. The customer sends "On my way". The website rings, the card shows "1 new message" and the tab title counts it.
  4. The owner opens the order. The count clears.
  5. The owner types half a reply while the customer sends another message. The owner's text and focus stay.
  6. The owner replies with a quick reply. The customer's Home card shows "1 new message".
  7. Mark it Picked up. Both sides show the closed line, and the messages stay readable.
- [ ] **Step 3: Deploy the website.**
  - Ask: "Put the website with the chat online?"
  - On yes, run `npx firebase-tools deploy --only hosting`.
- [ ] **Step 4: Publish a new app build.**
  - Ask: "Publish a new app build with the chat to the download page and push it?"
  - On yes, follow `Products/README.md` "The app download":
    1. Run `flutter build apk --release`, then `node tools/publish-apk.mjs`.
    2. `git add Products/downloads`, then `git commit -m "Download: new app build with the order chat"`.
    3. Push.
