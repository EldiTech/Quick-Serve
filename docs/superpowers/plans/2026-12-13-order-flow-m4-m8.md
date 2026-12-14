# Order flow part 2 (M4–M8) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A sent order can be paid by GCash (receipt proof), tracked live, cancelled, listed and ordered again by the customer, and run by a linked store owner from a dedicated store screen. Stores show their open status, address and phone.

**Architecture:**
- Pure Dart pieces, each unit-tested: the order record and its status rules, the change maps, the pickup code, open status, picture shrinking, and rebuilding a cart from a past order.
- Repositories grow behind their interfaces (`OrderRepository`, `StoreRepository`, a new `OwnerRepository`), with in-memory fakes in `test/support/`. **Every write** goes through a Firestore transaction with a 15-second limit, so nothing is ever queued offline and applied later.
- Phone features sit behind `DeviceServices` and `DeviceScope`. Time comes from `ClockScope`.
- The rules are tested on the Firestore emulator against a `demo-` project.

**Tech Stack:**
- The app: Flutter 3.50.1 / Dart ^3.14, `material_ui`, `cloud_firestore`, `firebase_auth`, `shared_preferences`.
- New packages (each checked to resolve on Flutter 3.50.1): `url_launcher` ^6.3.3, `image_picker` ^1.2.4, `image` ^4.13.1, `gal` ^3.0.1, `audioplayers` ^6.8.1.
- The rules tests: Node 26, with `@firebase/rules-unit-testing` ^6.0.0 and `firebase` ^13.0.0 (its peer). Node ≥ 24.12 is needed; this computer has 26.
- The emulator: `firebase-tools` (15.x needs Java 21).
- The store manager: ES modules, tested with `node --test`.

**Spec:** [docs/superpowers/specs/2026-12-13-order-tracking-payment-store-side-design.md](../specs/2026-12-13-order-tracking-payment-store-side-design.md). The words on screen are the spec's, verbatim. Each task's tests assert the strings it uses.

## Before Task 1

1. **Snapshot** (this folder is not a git repo):

   ```bash
   S="C:/Users/Azrael/AppData/Local/Temp/claude/s/265447783262/scratchpad/snapshot-before-m4-m8"
   mkdir -p "$S" && cd /d/Projects/Quickserve && cp -r lib test Products firestore.rules firestore.indexes.json firebase.json pubspec.yaml pubspec.lock android/app/src/main/AndroidManifest.xml "$S/"
   ```
   (Skip `Products/node_modules` if it exists.)
2. **Java 21:** ask the user before installing it. Only Task 3 needs it, and Task 3 must pass before the deploy in Task 15. The other tasks don't wait for it.
3. **Baseline:** run `flutter test` and `flutter analyze`. Expected: `All tests passed!` (183 tests) and `No issues found!`. If not, stop and report.

## Global Constraints

- **Each task ends with:** its new tests written first and seen failing; then `flutter test` showing `All tests passed!`; then `flutter analyze` showing `No issues found!`. A task that touches `Products/` also needs `cd Products && node --test "test/*.test.mjs"` to show `# fail 0`.
- **Time:** Philippine time (UTC+8, no daylight saving) everywhere, whatever the phone's time zone. Use `manilaWall`, `fromManila`, `dayLabel`, `timeLabel` and the helpers Task 2 adds to `lib/order/pickup.dart`. New screens read the time from `ClockScope.nowOf(context)`. Tests give `ClockScope` a fixed `now` and `tick: null`.
- **Money:** whole pesos (`int`), shown with `pesos()` (e.g. `₱1,250`).
- **Status values** are exactly `sent`, `confirmed`, `preparing`, `ready`, `pickedUp`, `declined`, `cancelled`. **Payment states** are exactly `due`, `checking`, `received`, `rejected`. A missing `payment` reads as `due`.
- **Writes:**
  - Every write to `orders`, `orders/*/files`, `stores`, `stores/*/menu`, `stores/*/images`, `members` and `invites` runs inside `runTransaction(...)`, with `.timeout(const Duration(seconds: 15))`.
  - Never use plain `set`/`update` for these.
  - Never throw inside a transaction handler: return an outcome value and throw after the transaction completes.
- **Limits:**
  - Reason and note: 1–120 characters after trimming.
  - `ref`: spaces removed, then `^\d{1,13}$`.
  - GCash number: `^09\d{9}$`. GCash name: 1–60 characters.
  - Pictures: long side ≤ 1600 px and ≤ 614,400 bytes, JPEG.
  - Invite code: 8 characters from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789`, valid 7 days.
  - Map pin: latitude 4–22, longitude 116–127.
- **Follow the existing patterns:**
  - `Brand.text(...)` and the `Brand` colours.
  - `showModalBottomSheet(showDragHandle: true, useSafeArea: true)`.
  - 48-point tap targets, and `Semantics` labels on icon-only buttons.
  - The `XScope.of(context)` InheritedWidget pattern, with a safe fallback when no scope is above.
- **Animations:** nothing on a new screen may repeat forever; tests use `pumpAndSettle`. While waiting for the first data, show text or a static placeholder, not a spinner.
- **Keep what's there:**
  - `QuickServeApp()` builds with no arguments.
  - All existing tests stay green. Changing one is allowed only where this plan says so.
  - `FakeOrderRepository` keeps `placed`, `calls`, `failNext`, `commitThenFail`, `throwOther` and `hold`, with the same behaviour.
- **Ask the user first** before:
  - installing Java
  - any command against the real project `quick-serve-7ec9c` (reading indexes, deploying)
  - any write to the live database

## Review Focus

1. **A part-1 order** (no `payment`, no `updatedAt`). It reads as `due`, shows "Waiting for payment", can be paid (rules test 22, Task 2 tests) and appears in the Orders tab (Task 10).
2. **Two people tap at once:** the customer cancels while the owner taps "Payment received". The transaction's re-read catches it, and the loser sees "This order changed before your tap went through. It now shows the latest." (Task 5 fake contract, Task 13 widget test). The rules refuse it too (rules test 16).
3. **A phone not on Philippine time, near midnight:**
   - "Open · closes" uses the Manila weekday (Task 1).
   - "Done today" starts at Manila midnight (Task 13).
   - "Declined in the last 24 hours" is measured from `updatedAt` (Task 10).
4. **Order again against a changed menu:** an item sold out, removed, a size renamed, an add-on removed, the cart holding another store's order, or a full cart (Task 11).
5. **A see-through or huge picture, or a failed upload:**
   - It's flattened onto white and shrunk, or refused with "That picture is too big. Try a screenshot instead." (Task 4).
   - A failed upload keeps the chosen receipt and the payment state (Task 9).

## File map

| File | Responsibility |
|---|---|
| `lib/common/clock.dart` (new) | `ClockScope`: the time for new screens, ticking every 30 s |
| `lib/stores/store_data.dart` | `Store` gains `address`, `phone`, `geo`, `paused`, `gcash`; new `GcashInfo` |
| `lib/stores/open_status.dart` (new) | `openStatus`, `isOpenNow` |
| `lib/order/pickup.dart` | gains `pickupLabel` (moved), `pickupShort`, `weekdayLabel`, `manilaDay`, `manilaMidnight` |
| `lib/order/order_record.dart` (new) | `OrderRecord`, enums, `pickupCode`, chips, headlines, change maps, `stillAsSeen`, `mergeOrders` |
| `lib/order/order_repository.dart` | `OrderRepository` gains watch, change, receipt methods; `orderData` adds `payment` |
| `lib/stores/store_repository.dart` | `StoreRepository.image(storeId, imageId)` |
| `lib/store_side/owner_repository.dart` (new) | `OwnerRepository`, `OwnerScope`, `normalizeInviteCode`, messages |
| `lib/device/device_services.dart` (new) | `DeviceServices`, `PhoneDeviceServices`, `NoDeviceServices`, `DeviceScope`, `shrinkToJpeg`, `mapsUri`, `telUri`, `formatPhone` |
| `lib/about/about_page.dart` (new) | About as a pushed page |
| `lib/orders/` (new folder) | `orders_tab.dart`, `order_row.dart`, `order_track_screen.dart`, `pay_card.dart`, `order_parts.dart` (chip, steps, items), `active_order_cards.dart`, `order_again.dart` |
| `lib/order/start_new_dialog.dart` (new) | `confirmStartNew`, taken out of `product_sheet.dart` |
| `lib/store_side/` (new folder) | `link_store_sheet.dart`, `store_side_screen.dart`, `owner_store_cards.dart`, `orders_board.dart`, `store_order_screen.dart`, `reason_sheet.dart`, `menu_switches.dart`, `store_settings.dart` |
| `Products/lib/details.js` (new) | `parsePin`, `pinText`, `newInviteCode`, `inviteDoc` |
| `rules-test/` (new) | `package.json`, `orders.test.mjs`, `README.md` |
| `firestore.indexes.json` | the 5 indexes from spec section 7 |
| `test/support/` | `fake_orders.dart` (extended), new `fake_owners.dart`, `fake_stores.dart`, `fake_device.dart`, `sample_orders.dart`, `test_app.dart` |

---

### Task 1: Clock, store details, open status

**Files:**
- Create: `lib/common/clock.dart`, `lib/stores/open_status.dart`, `test/open_status_test.dart`, `test/clock_test.dart`
- Modify: `lib/stores/store_data.dart`, `lib/order/pickup.dart` (add `weekdayLabel` only), `test/order_data_test.dart`

**Interfaces:**
- Produces:
  ```dart
  // lib/common/clock.dart
  class ClockScope extends StatefulWidget {
    const ClockScope({super.key, this.now = DateTime.now,
        this.tick = const Duration(seconds: 30), required this.child});
    final DateTime Function() now;
    final Duration? tick;          // null: never ticks (tests)
    final Widget child;
    /// now(), and rebuilds the caller on every tick; DateTime.now() without a scope.
    static DateTime nowOf(BuildContext context);
  }
  // lib/stores/store_data.dart
  @immutable class GcashInfo {
    const GcashInfo({required this.qrImageId, required this.number, required this.name});
    final String qrImageId; final String number; final String name;
  }
  // Store gains (constructor named params with these defaults):
  //   address = '', phone = '', geo (({double lat, double lng})?) = null,
  //   paused = false, gcash (GcashInfo?) = null.
  // lib/stores/open_status.dart
  bool isOpenNow(Store store, DateTime now);   // open <= minute < close, Manila weekday
  String? openStatus(Store store, DateTime now);
  // lib/order/pickup.dart
  String weekdayLabel(int weekday);            // 1 → 'Mon' … 7 → 'Sun'
  ```
- `Store.fromMap` reads:
  - `address` and `phone`: trimmed strings, or `''`.
  - `geo`: a map whose `lat` and `lng` are numbers inside the Philippines box; otherwise `null`.
  - `paused`: `data['paused'] == true`.
  - `gcash`: `{qr: {id: non-empty string, …}, number, name}`, giving `GcashInfo(qr.id, number, name.trim())`. It's `null` unless the id is non-empty, the number matches `^09\d{9}$` and the trimmed name is 1–60 characters.
- `Store.forCategory` copies all five new fields.
- `openStatus` returns:
  - `null` with no hours
  - `'Not taking orders right now'` when paused
  - `'Open · closes ${timeLabel(...)}'` when open now
  - `'Closed · opens ${time}'` when today's hours start later today
  - otherwise `'Closed · opens ${weekdayLabel(d)} ${time}'` for the first of the next 7 days that has hours

  Times are built with `timeLabel(fromManila(day, minutes))`.
- `ClockScope`'s state runs `Timer.periodic(tick)` (cancelled in `dispose`) and exposes `now()` through an InheritedWidget that notifies on every tick.

- [ ] **Step 1: Write the failing tests.**
  - `test/open_status_test.dart`:
    - **Drip & Co** (hours 07:00–21:00 every day, `OpenHours(420, 1260)`):
      - `DateTime.utc(2026,12,15,2,0)` (Tue 10:00 Manila) gives `'Open · closes 9:00 PM'`, and `isOpenNow` is true.
      - `DateTime.utc(2026,12,14,21,0)` (Tue 05:00) gives `'Closed · opens 7:00 AM'`.
      - `DateTime.utc(2026,12,15,13,0)` (Tue 21:00, closing is exclusive) gives `'Closed · opens Wed 7:00 AM'`.
      - `DateTime.utc(2026,12,14,16,30)` (Tue 00:30) gives `'Closed · opens 7:00 AM'`. A phone on UTC would wrongly see Monday 16:30 and say "Open".
    - **Papa Chef's** (Tue–Sun 10:00–21:00, no Monday): `DateTime.utc(2026,12,14,14,0)` (Mon 22:00) gives `'Closed · opens Tue 10:00 AM'`.
    - With no hours: `null`. Paused Drip & Co at Tue 10:00: `'Not taking orders right now'`.
  - `test/order_data_test.dart`, new group `'store details'`:
    - `address: '  12 Rizal St  '` gives `'12 Rizal St'`.
    - `phone: '0917 123 4567'` is kept as typed.
    - `geo: {'lat': 14.5995, 'lng': 120.9842}` gives `(lat: 14.5995, lng: 120.9842)`; `geo: {'lat': 40.0, 'lng': 120.0}` gives `null`.
    - `paused: true` gives true; a missing `paused` gives false.
    - A valid `gcash` gives `GcashInfo('qr1', '09171234567', 'Juan D.')`. `number: '0917123'` gives `null`, and so does a missing `qr`.
    - `forCategory('Food')` keeps all five fields.
  - `test/clock_test.dart`:
    - A `ClockScope(now: () => t, tick: Duration(seconds: 30))` around a `Builder` showing `ClockScope.nowOf(context).toIso8601String()`.
    - Change the closure's time, then `tester.pump(const Duration(seconds: 30))`: the text shows the new time.
    - With `tick: null`, no `Timer` is pending at the end of the test (the test passes without "A Timer is still pending").
- [ ] **Step 2:** Run `flutter test test/open_status_test.dart test/order_data_test.dart test/clock_test.dart`. Expected: FAIL (compile errors for the missing names).
- [ ] **Step 3:** Implement the code.
- [ ] **Step 4:** Run the same command, then `flutter test` and `flutter analyze`. Expected: `All tests passed!` and `No issues found!`.

### Task 2: The order record (pure), pickup helpers, `payment` on new orders

**Files:**
- Create: `lib/order/order_record.dart`, `test/order_record_test.dart`
- Modify:
  - `lib/order/pickup.dart`: move `pickupLabel` and `_wallDay` here from `checkout_screen.dart`, with `_wallDay` renamed `manilaDay`.
  - `lib/order/checkout_screen.dart`: import them.
  - `lib/order/order_repository.dart`: `orderData` adds `'payment': {'state': 'due'}`, and `FirestoreOrderRepository.place` adds `'updatedAt': FieldValue.serverTimestamp()` next to `createdAt`.
  - `test/order_repository_test.dart`

**Interfaces:**
- Produces:
  ```dart
  // lib/order/pickup.dart
  DateTime manilaDay(DateTime instant);        // the Manila date at 00:00 (UTC fields)
  DateTime manilaMidnight(DateTime now);       // the instant of today's 00:00 in Manila
  String pickupLabel({required bool asap, required DateTime at, required DateTime now}); // moved, unchanged
  String pickupShort(DateTime at, DateTime now);
  //   'Today' → '2:30 PM'; otherwise '${dayLabel(manilaDay(at), now)} · 2:30 PM'
  //   ('Tomorrow · 2:30 PM', 'Fri 18 Dec · 2:30 PM')

  // lib/order/order_record.dart
  enum OrderStatus { sent, confirmed, preparing, ready, pickedUp, declined, cancelled }
  enum PaymentState { due, checking, received, rejected }
  const currentStatuses = {OrderStatus.sent, OrderStatus.confirmed,
                           OrderStatus.preparing, OrderStatus.ready};
  String pickupCode(String orderId);
  @immutable class OrderItem {
    const OrderItem({required this.productId, required this.name, required this.qty,
        required this.unitPrice, required this.lineTotal, this.note = '',
        this.size, this.choices = const [], this.addons = const []});
    final String productId; final String name; final int qty;
    final int unitPrice; final int lineTotal; final String note;
    final ChosenOption? size;                  // group 'Size'
    final List<ChosenOption> choices; final List<ChosenOption> addons;
  }
  @immutable class OrderRecord {
    factory OrderRecord.fromMap(String id, Map<String, dynamic> data);  // never throws
    final String id, uid, storeId, storeName, customerName, customerPhone;
    final List<OrderItem> items; final int total;
    final bool asap; final DateTime pickupAt;
    final OrderStatus status; final PaymentState payment;
    final String? paymentRef, paymentNote, reason;
    final DateTime? createdAt, updatedAt;
    String get code;                 // pickupCode(id)
    int get itemCount;               // sum of qty
    bool get isCurrent;              // currentStatuses.contains(status)
    bool get canCancel;              // status == sent
    bool get canPay;                 // status == sent && payment in {due, rejected}
    int get stepIndex;               // sent 0, confirmed 1, preparing 2, ready 3, pickedUp 4, else -1
    String get customerChip;
    String get storeChip;
    String get headline;
    // Change maps; the repository adds updatedAt.
    Map<String, Object?> sendProofChange(String? ref);
    Map<String, Object?> cancelChange();
    Map<String, Object?> confirmPaymentChange();
    Map<String, Object?> rejectPaymentChange(String note);
    Map<String, Object?> startPreparingChange();
    Map<String, Object?> readyChange();
    Map<String, Object?> pickedUpChange();
    Map<String, Object?> declineChange(String reason);
  }
  /// The order still has [seen]'s status and payment state.
  bool stillAsSeen(OrderRecord seen, OrderRecord current);
  /// Both lists by id; an id in both keeps [a]'s copy.
  List<OrderRecord> mergeOrders(List<OrderRecord> a, List<OrderRecord> b);
  ```
- **`pickupCode`:**
  - Compute `h`: start at `0x811c9dc5`; for each UTF-16 code unit `c` of the id, set `h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF`.
  - The letter is `'ABCDEFGHJKLMNPQRSTUVWXYZ'[h % 24]`, followed by `((h ~/ 24) % 1000)` padded to 3 digits.
- **Chips:**

  | Status | Payment | `customerChip` | `storeChip` |
  |---|---|---|---|
  | sent | due | Waiting for payment | Waiting for payment |
  | sent | checking | Checking payment | Check payment |
  | sent | rejected | Payment not found | Payment not found |
  | confirmed | any | Payment confirmed | Payment confirmed |
  | preparing | any | Preparing | Preparing |
  | ready | any | Ready for pickup | Ready for pickup |
  | pickedUp | any | Picked up | Picked up |
  | declined | any | Declined | Declined |
  | cancelled | any | Cancelled | Cancelled |
- **Headlines:**

  | Status | `headline` |
  |---|---|
  | sent | `Order sent to {store}` |
  | confirmed | `{store} confirmed your payment` |
  | preparing | `{store} is preparing your order` |
  | ready | `Ready for pickup at {store}` |
  | pickedUp | `Picked up from {store}` |
  | declined | `Declined by {store}` |
  | cancelled | `You cancelled this order.` |
- **Change maps:**

  | Method | Map |
  |---|---|
  | `sendProofChange(ref)` | `{'payment': {'state': 'checking', if (ref != null) 'ref': ref}}` |
  | `cancelChange()` | `{'status': 'cancelled'}` |
  | `confirmPaymentChange()` | `{'status': 'confirmed', 'payment': {'state': 'received', if (paymentRef != null) 'ref': paymentRef}}` |
  | `rejectPaymentChange(note)` | `{'payment': {'state': 'rejected', if (paymentRef != null) 'ref': paymentRef, 'note': clip(note)}}` |
  | `startPreparingChange()` | `{'status': 'preparing'}` |
  | `readyChange()` | `{'status': 'ready'}` |
  | `pickedUpChange()` | `{'status': 'pickedUp'}` |
  | `declineChange(reason)` | `{'status': 'declined', 'reason': clip(reason)}` |

  `clip` trims, throws `ArgumentError` when the result is empty, and cuts it to 120 characters.
- **`fromMap` reads:**
  - An unknown or missing `status` gives `sent`.
  - A `payment` that is missing or not a map gives `due`, and an unknown state gives `due`. `ref` and `note` are read when they're strings.
  - `items`: map entries with a string `name` and a numeric `qty`; anything else is skipped. `size` `{name, price}` becomes `ChosenOption('Size', name, price)`. `choices` and `addons` entries are `{group, name, price}`.
  - `pickup.at` (a `Timestamp`) gives `pickupAt`; when it's missing, `DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)`.
  - `createdAt` and `updatedAt` (`Timestamp`s) give `DateTime`s, or `null`.

- [ ] **Step 1: Write the failing tests** (`test/order_record_test.dart`, plus one in `test/order_repository_test.dart`):
  - `pickupCode('order1') == 'C614'` and `pickupCode('order2') == 'R546'`. Two hundred ids (`'id$i'`) all match `^[A-HJ-NP-Z]\d{3}$`.
  - A part-1 map (status sent, no payment, no updatedAt):
    - `payment == PaymentState.due`, `canPay`, `canCancel`, `isCurrent`
    - `customerChip == 'Waiting for payment'`, `stepIndex == 0`
    - `updatedAt == null`
  - One table-driven test over every status, covering `stepIndex`, `customerChip`, `storeChip` and `headline` (store "Drip & Co"), plus sent with checking and with rejected.
  - The change maps:
    - `sendProofChange('123')` gives the map above; `sendProofChange(null)` gives `{'payment': {'state': 'checking'}}`.
    - `confirmPaymentChange()` on a `checking` order with ref `'123'` gives `{'status': 'confirmed', 'payment': {'state': 'received', 'ref': '123'}}`.
    - `rejectPaymentChange('  not in GCash  ')` has the note `'not in GCash'`. A 130-character note is cut to 120. `declineChange('   ')` throws `ArgumentError`.
  - `fromMap`:
    - items `['junk', {'name': 'Iced Latte', 'qty': 1, 'unitPrice': 98, 'lineTotal': 98, 'size': {'name': 'Large', 'price': 98}}]` gives one item whose `size == ChosenOption('Size', 'Large', 98)`.
    - `status: 'weird'` gives `sent`.
  - `stillAsSeen` is false when only the payment state differs. `mergeOrders` keeps `a`'s copy for a shared id.
  - `pickupShort`, with `now = DateTime.utc(2026,12,15,2,0)` (Tue 10:00 Manila):
    - at Tue 14:30 Manila gives `'2:30 PM'`
    - at Wed 14:30 gives `'Tomorrow · 2:30 PM'`
    - at Fri 18 Dec 14:30 gives `'Fri 18 Dec · 2:30 PM'`
  - `manilaMidnight(DateTime.utc(2026,12,14,16,30)) == DateTime.utc(2026,12,14,16,0)`.
  - `order_repository_test.dart`: `orderData(...)['payment']` equals `{'state': 'due'}`.
- [ ] **Step 2:** Run `flutter test test/order_record_test.dart test/order_repository_test.dart`. Expected: FAIL (missing names).
- [ ] **Step 3:** Implement the code.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze`. Expected: all pass, no issues.

### Task 3: Rules, tested on the emulator (needs Java 21)

**Gate: ask the user,** then install Java:

```bash
winget install --id EclipseAdoptium.Temurin.21.JDK -e --accept-source-agreements --accept-package-agreements
```

Find the folder with `ls "/c/Program Files/Eclipse Adoptium/"` (it's named like `jdk-21.0.x.y-hotspot`). Every emulator command below starts with `PATH="/c/Program Files/Eclipse Adoptium/<that folder>/bin:$PATH"`, because the current shell won't see the new PATH. Without Java, stop this task and tell the user; nothing gets deployed in Task 15 until it passes.

**Files:**
- Modify: `firestore.rules`
- Create: `rules-test/package.json`, `rules-test/orders.test.mjs`, `rules-test/README.md` (what it tests, how to run it, Java 21)

**`rules-test/package.json`:**
```json
{
  "name": "quickserve-rules-test",
  "private": true,
  "type": "module",
  "devDependencies": {
    "@firebase/rules-unit-testing": "^6.0.0",
    "firebase": "^13.0.0"
  }
}
```

**The rules changes, exactly:**

1. In `validStore(d)`, after the `leadDays` check:
   ```
        && (!('paused' in d) || d.paused is bool)
        && (!('gcash' in d) || d.gcash == null
            || (d.gcash is map
                && d.gcash.keys().hasOnly(['qr', 'number', 'name'])
                && d.gcash.qr is map
                && imageRef(d.gcash, 'qr')
                && d.gcash.number is string && d.gcash.number.matches('^09[0-9]{9}$')
                && d.gcash.name is string && d.gcash.name.size() > 0 && d.gcash.name.size() <= 60))
   ```
2. In `ownerFieldsOnly()`, add `'paused', 'gcash'` to the list.
3. Replace everything from the comment `// Orders. A customer creates…` up to (not including) `// Everything else is closed…` with:
   ```
    // ---- Orders ----
    // status: sent → confirmed → preparing → ready → pickedUp; or declined
    // (by the store, with a reason) or cancelled (by the customer, while sent).
    // payment: due → checking (receipt sent) → received; or rejected (with the
    // store's note), then checking again. A part-1 order has no payment field:
    // it reads as due. Every change sets updatedAt to the request time.

    function payOf(d) {
      return d.get('payment', {'state': 'due'});
    }

    function changedKeys() {
      return request.resource.data.diff(resource.data).affectedKeys();
    }

    function stamped() {
      return request.resource.data.updatedAt == request.time;
    }

    function shortText(v) {
      return v is string && v.size() > 0 && v.size() <= 120;
    }

    function validOrder(d) {
      return d.keys().hasOnly(['uid', 'storeId', 'storeName', 'customer', 'items', 'total',
                               'pickup', 'termsAccepted', 'status', 'payment',
                               'createdAt', 'updatedAt'])
        && d.uid == request.auth.uid
        && d.status == 'sent'
        && d.payment == {'state': 'due'}
        && d.storeId is string
        && exists(/databases/$(database)/documents/stores/$(d.storeId))
        && get(/databases/$(database)/documents/stores/$(d.storeId)).data.get('paused', false) != true
        && d.storeName is string && d.storeName.size() <= 60
        && d.customer is map && d.customer.keys().hasOnly(['name', 'phone'])
        && d.customer.name is string && d.customer.name.size() > 0 && d.customer.name.size() <= 60
        && d.customer.phone is string && d.customer.phone.size() > 0 && d.customer.phone.size() <= 24
        && d.items is list && d.items.size() >= 1 && d.items.size() <= 50
        && d.total is int && d.total >= 0 && d.total <= 1000000
        && d.pickup is map && d.pickup.keys().hasOnly(['asap', 'at'])
        && d.pickup.asap is bool && d.pickup.at is timestamp
        // Not in the past (10 minutes' grace for a phone clock that's a little
        // off), and no further ahead than any store's booking window.
        && d.pickup.at > request.time - duration.value(10, 'm')
        && d.pickup.at < request.time + duration.value(40, 'd')
        // Item contents can't be checked here (rules can't look inside each
        // list entry). The store checks the total against the GCash payment.
        && d.termsAccepted is bool
        && d.createdAt == request.time
        && d.updatedAt == request.time;
    }

    function isCustomer() {
      return signedIn() && resource.data.uid == request.auth.uid;
    }

    function isStore() {
      return isMember(resource.data.storeId);
    }

    // The customer sends their GCash receipt (uploaded first to files/receipt).
    function sendsProof(orderId) {
      let after = request.resource.data.payment;
      return isCustomer()
        && resource.data.status == 'sent'
        && payOf(resource.data).state in ['due', 'rejected']
        && changedKeys().hasOnly(['payment', 'updatedAt'])
        && after.keys().hasOnly(['state', 'ref'])
        && after.state == 'checking'
        && (!('ref' in after) || (after.ref is string && after.ref.matches('^[0-9]{1,13}$')))
        && exists(/databases/$(database)/documents/orders/$(orderId)/files/receipt)
        && stamped();
    }

    function cancels() {
      return isCustomer()
        && resource.data.status == 'sent'
        && changedKeys().hasOnly(['status', 'updatedAt'])
        && request.resource.data.status == 'cancelled'
        && stamped();
    }

    function confirmsPayment() {
      let before = payOf(resource.data);
      let after = request.resource.data.payment;
      return isStore()
        && resource.data.status == 'sent'
        && before.state == 'checking'
        && changedKeys().hasOnly(['status', 'payment', 'updatedAt'])
        && request.resource.data.status == 'confirmed'
        && after.diff(before).affectedKeys().hasOnly(['state'])
        && after.state == 'received'
        && stamped();
    }

    function rejectsPayment() {
      let before = payOf(resource.data);
      let after = request.resource.data.payment;
      return isStore()
        && resource.data.status == 'sent'
        && before.state == 'checking'
        && changedKeys().hasOnly(['payment', 'updatedAt'])
        && after.diff(before).affectedKeys().hasOnly(['state', 'note'])
        && after.state == 'rejected'
        && shortText(after.note)
        && stamped();
    }

    function storeMoves(from, to) {
      return isStore()
        && resource.data.status == from
        && changedKeys().hasOnly(['status', 'updatedAt'])
        && request.resource.data.status == to
        && stamped();
    }

    function declines() {
      return isStore()
        && resource.data.status in ['sent', 'confirmed', 'preparing', 'ready']
        && changedKeys().hasOnly(['status', 'reason', 'updatedAt'])
        && request.resource.data.status == 'declined'
        && shortText(request.resource.data.reason)
        && stamped();
    }

    match /orders/{orderId} {
      // resource == null: part 1's send first checks whether this id was already sent.
      allow get: if signedIn()
        && (resource == null
            || resource.data.uid == request.auth.uid
            || isMember(resource.data.storeId));
      // Queries must be limited to the customer's own uid (uid ==), or to one
      // store (storeId ==) that the person owns.
      allow list: if signedIn()
        && (resource.data.uid == request.auth.uid || isMember(resource.data.storeId));
      allow create: if signedIn() && validOrder(request.resource.data);
      allow update: if sendsProof(orderId) || cancels() || confirmsPayment() || rejectsPayment()
        || storeMoves('confirmed', 'preparing') || storeMoves('preparing', 'ready')
        || storeMoves('ready', 'pickedUp') || declines();

      // The customer's GCash receipt. Only files/receipt.
      match /files/{file} {
        function order() {
          return get(/databases/$(database)/documents/orders/$(orderId)).data;
        }
        allow get: if signedIn() && file == 'receipt'
          && (order().uid == request.auth.uid || isMember(order().storeId));
        allow create, update: if signedIn() && file == 'receipt'
          && order().uid == request.auth.uid
          && order().status == 'sent'
          && payOf(order()).state in ['due', 'rejected']
          && validImage(request.resource.data);
      }
    }

   ```
   Also update the header comment's "Tests:" lines to point to `rules-test/README.md`.

**Test setup** (`rules-test/orders.test.mjs`, `node:test` + `node:assert`):
- `initializeTestEnvironment({projectId: 'demo-quickserve', firestore: {rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'), host: '127.0.0.1', port: 8080}})`. Use `beforeEach(clearFirestore)` and seed with `withSecurityRulesDisabled`, and call `testEnv.cleanup()` in `after`.
- **Users:** `alice` and `bob` (customers), `owner` (with `members/drip-and-co_owner`, role `owner`), `other` (with `members/west-side_other`).
- **Stores:** `drip-and-co` and `west-side` (`{name}`), and `paused-shop` (`{name: 'Paused', paused: true}`). A menu item `stores/drip-and-co/menu/latte` `{name: 'Iced Latte', price: 98, available: true}`.
- **A valid new order (alice):**
  - `{uid: 'alice', storeId: 'drip-and-co', storeName: 'Drip & Co'}`
  - `customer: {name: 'Ana', phone: '09171234567'}`
  - `items: [{name: 'Iced Latte', qty: 1}]`, `total: 98`
  - `pickup: {asap: true, at: Timestamp.fromMillis(Date.now() + 15 * 60000)}`
  - `termsAccepted: false`, `status: 'sent'`, `payment: {state: 'due'}`
  - `createdAt: serverTimestamp()`, `updatedAt: serverTimestamp()`
- `seedOrder(id, overrides)` writes the same with rules off, with `Timestamp.now()` for both times.
- **A receipt** is `{data: Bytes.fromUint8Array(new Uint8Array(1000)), type: 'image/jpeg', w: 10, h: 10, createdAt: serverTimestamp()}`.

- [ ] **Step 1: Write the failing tests**, with these exact names, using `assertSucceeds` and `assertFails`:
  1. `customer creates a valid order`
  2. `create refused: payment not due`
  3. `create refused: store paused`
  4. `create refused: no updatedAt`
  5. `customer and store owner read the order; others cannot`: alice and owner ok; bob and other refused.
  6. `customer lists own orders; owner lists the store's orders; others cannot`. These succeed:
     - alice, `where('uid','==','alice')`
     - owner, `where('storeId','==','drip-and-co')`
     - owner, the same plus `where('status','in',['sent','confirmed','preparing','ready'])`

     These are refused:
     - alice, `where('storeId','==','drip-and-co')`
     - other, `where('storeId','==','drip-and-co')`
     - bob, `where('uid','==','alice')`
  7. `receipt: customer uploads while due; not while checking; not over 614400 bytes; not another file name; not another customer`
  8. `receipt: store owner reads it; another customer cannot`
  9. `send proof: after the receipt; not without it; ref must be 1-13 digits`: `'abc'` and 14 digits are refused.
  10. `customer cannot mark paid, change the total or move the status`
  11. `customer cancels while sent; not after confirmed`
  12. `owner confirms payment only while checking; other owners and the customer cannot`
  13. `owner rejects payment with a 1-120 character note`: `''` and 121 characters are refused.
  14. `owner moves confirmed → preparing → ready → pickedUp; no skipping`: sent→ready and preparing→pickedUp are refused.
  15. `owner declines from sent, confirmed, preparing or ready with a reason; not after pickup; not without a reason`
  16. `after a cancel, the owner's confirm is refused`
  17. `updatedAt must be the request time`: `Timestamp.fromMillis(0)` is refused.
  18. `owner cannot change the total along with the status`
  19. `owner pauses the store and sets GCash; a customer cannot; bad GCash refused`: the number `'0917'` is refused, and so is an extra key in `gcash`.
  20. `owner switches a menu item off`: `update({available: false, updatedAt: serverTimestamp()})`.
  21. `invite claim: a valid code works; expired or used refused`: one batch, set the member and update the invite, as `claimsInvite` expects.
  22. `part-1 order (no payment field): customer can send proof`
- [ ] **Step 2:** Run `cd rules-test && npm install && cd ..`, then:

  ```bash
  PATH="…/bin:$PATH" npx --yes firebase-tools emulators:exec --only firestore --project demo-quickserve "node --test rules-test/orders.test.mjs"
  ```
  Expected, against the old rules: the tests for new behaviour FAIL, and test 21 passes.
- [ ] **Step 3:** Apply the rules changes above.
- [ ] **Step 4:** Run the same command. Expected: `# fail 0`.
  - **If test 6's owner query is refused even with `storeId ==`:** the emulator doesn't resolve `isMember(resource.data.storeId)` for that query. Stop and tell the user; don't loosen the rule.

### Task 4: Phone features and picture shrinking

**Files:**
- Run: `flutter pub add url_launcher:^6.3.3 image_picker:^1.2.4 image:^4.13.1 gal:^3.0.1 audioplayers:^6.8.1`
- Modify:
  - `pubspec.yaml`: under `flutter: assets:` add `- assets/sounds/`.
  - `android/app/src/main/AndroidManifest.xml`, exactly:
    - before `<application`, add `<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="29" />`
    - add `android:requestLegacyExternalStorage="true"` to `<application>`
    - inside `<queries>`, next to `PROCESS_TEXT`, add two `<intent>`s with `<action android:name="android.intent.action.VIEW" />`, one with `<data android:scheme="https" />` and one with `<data android:scheme="tel" />`
  - `lib/main.dart`: `QuickServeApp` gains `this.device = const NoDeviceServices()` and wraps everything in `DeviceScope(device: device, child: ClockScope(child: …))`; `main()` passes `device: PhoneDeviceServices()`.
- Create:
  - `lib/device/device_services.dart`
  - `test/device_test.dart`
  - `test/support/fake_device.dart`
  - `assets/sounds/new_order.wav`, made by `<scratchpad>/make_chime.mjs` (Node). The chime: 880 Hz for 0.18 s, then 1320 Hz for 0.22 s, with 10 ms fades at each note's ends, amplitude 0.6, 16-bit PCM mono at 22050 Hz, written with a RIFF header. Run it with `node make_chime.mjs d:/Projects/Quickserve/assets/sounds/new_order.wav`.

**Interfaces:**
```dart
const maxImageBytes = 614400;
const maxImageSide = 1600;
@immutable class PickedImage {
  const PickedImage(this.jpeg, this.width, this.height);
  final Uint8List jpeg; final int width; final int height;
}
class PictureTooBigException implements Exception { const PictureTooBigException(); }
const pictureTooBigMessage = 'That picture is too big. Try a screenshot instead.';
/// Decode; if the long side > maxImageSide, copyResize so it equals maxImageSide
/// (aspect kept, Interpolation.average); composite onto an opaque white image
/// (fill(…, color: ColorRgb8(255, 255, 255)), then compositeImage); encodeJpg at
/// quality 85, 70, 55, 40 until length <= maxBytes. Null when not a picture or still too big.
PickedImage? shrinkToJpeg(Uint8List bytes, {int maxBytes = maxImageBytes});
Uri mapsUri({({double lat, double lng})? geo, required String address});
//   Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': geo != null ? '${geo.lat},${geo.lng}' : address})
Uri telUri(String phone);        // Uri(scheme: 'tel', path: phone with only digits and '+')
String formatPhone(String number); // '09171234567' → '0917 123 4567'; anything else unchanged
abstract interface class DeviceServices {
  Future<bool> openMaps({({double lat, double lng})? geo, required String address});
  Future<bool> call(String phone);
  /// Null when the person cancels; throws PictureTooBigException.
  Future<PickedImage?> pickImage();
  Future<bool> saveImage(Uint8List bytes, String name);
  Future<void> ring();
  Future<void> copy(String text);
}
class PhoneDeviceServices implements DeviceServices { … }
class NoDeviceServices implements DeviceServices { const NoDeviceServices(); … } // false / null / nothing
class DeviceScope extends InheritedWidget {
  static DeviceServices of(BuildContext context); // NoDeviceServices without a scope
}
```

**What `PhoneDeviceServices` does:**
- `openMaps` and `call`: `launchUrl(uri, mode: LaunchMode.externalApplication)`, returning false on any exception.
- `pickImage`: `ImagePicker().pickImage(source: ImageSource.gallery)`, with no size options; then `readAsBytes()`; then `compute(shrinkToJpeg, bytes)`. A null result throws `PictureTooBigException`.
- `saveImage`: `if (!await Gal.hasPermission()) await Gal.requestPermission();`, then `Gal.putImageBytes(bytes, name: name)` (no extension). A `GalException` returns false.
- `ring`: one `AudioPlayer` kept for the app's life, set to `PlayerMode.lowLatency`, plays `AssetSource('sounds/new_order.wav')`, then `HapticFeedback.vibrate()`.
- `copy`: `Clipboard.setData(ClipboardData(text: text))`.

**`FakeDeviceServices`:**
- It records `maps`, `calls`, `saved` (name to bytes), `copied`, and a `rings` count.
- It has `PickedImage? nextPick`, `bool pickTooBig` and `bool saveResult = true`.

- [ ] **Step 1: Write the failing tests** (`test/device_test.dart`):
  - Pictures are built with `package:image` (`Image(width:, height:, numChannels: 4)`, `fill`, `encodePng`).
  - **3000×1000 opaque red:** gives `width 1600, height 533`; the bytes start with `0xFF, 0xD8`; the length is ≤ 614400.
  - **200×200 see-through, with a black 100×100 square in the middle:** decoding the JPEG, pixel (5,5) has r, g and b ≥ 245, and pixel (100,100) has r, g and b ≤ 30.
  - **400×300:** stays 400×300.
  - **`Uint8List.fromList([1, 2, 3])`:** gives `null`.
  - **400×400 random noise (`Random(1)`), with `maxBytes: 1000`:** gives `null`.
  - **`mapsUri`:**
    - with geo `(14.5995, 120.9842)`, it equals `Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': '14.5995,120.9842'})`
    - with only the address `'12 Rizal St, Manila'`, the same form with that query
  - **`telUri`:** `'0917 123 4567'` gives `Uri(scheme: 'tel', path: '09171234567')`; `'+63 917 123 4567'` gives the path `'+639171234567'`.
  - **`formatPhone`:** `'09171234567'` gives `'0917 123 4567'`; `'8123-4567'` is unchanged.
- [ ] **Step 2:** Run `flutter test test/device_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the code, write the chime, and edit the manifest and `main.dart`.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze` (all pass, no issues). Then `flutter build apk --debug`. Expected: `√ Built build\app\outputs\flutter-apk\app-debug.apk`, which proves the five plugins build for Android.

### Task 5: Repositories, fakes and test helpers

**Files:**
- Modify:
  - `lib/order/order_repository.dart`, `lib/stores/store_repository.dart`, `test/support/fake_orders.dart`
  - `lib/main.dart`: `_connect()` returns 4 repositories, adding `FirestoreOwnerRepository()` or `const UnavailableOwnerRepository()`. `QuickServeApp` gains `this.owners = const UnavailableOwnerRepository()` and wraps in `OwnerScope`.
  - The private store fakes in `test/checkout_test.dart`, `test/order_bar_test.dart`, `test/order_screen_test.dart`, `test/product_sheet_test.dart`, `test/store_page_test.dart` and `test/stores_test.dart`: add `@override Future<Uint8List?> image(String storeId, String imageId) async => null;`
- Create:
  - `lib/store_side/owner_repository.dart`
  - in `test/support/`: `fake_owners.dart`, `fake_stores.dart`, `sample_orders.dart`, `test_app.dart`
  - `test/owner_repository_test.dart`, `test/fakes_contract_test.dart`

**Interfaces:**
```dart
// lib/order/order_repository.dart
const notSavedMessage = 'Not saved. Check your connection and try again.';
const orderChangedMessage =
    'This order changed before your tap went through. It now shows the latest.';
const receiptNotSentMessage = 'Not sent. Check your connection and try again.';
abstract interface class OrderRepository {
  String newOrderId();
  Future<Map<String, dynamic>?> place(String id, Map<String, dynamic> data);
  Stream<OrderRecord?> watchOrder(String id);                 // null: no such order
  Stream<List<OrderRecord>> watchMine(String uid);
  Stream<List<OrderRecord>> watchStoreOrders(String storeId, DateTime since);
  Future<void> change(OrderRecord seen, Map<String, Object?> change);
  Future<void> uploadReceipt(String orderId, PickedImage picture);
  Future<Uint8List?> receipt(String orderId);
}
// lib/stores/store_repository.dart
//   StoreRepository gains: Future<Uint8List?> image(String storeId, String imageId);
// lib/store_side/owner_repository.dart
const wrongCodeMessage = "That code didn't work. Ask QuickServe for a new one.";
const expiredCodeMessage = 'That code has expired. Ask QuickServe for a new one.';
const notLinkedMessage = 'Not linked. Check your connection and try again.';
const chooseQrMessage = 'Choose your GCash QR picture';
class OwnerException implements Exception { const OwnerException(this.message); final String message; }
String? normalizeInviteCode(String text);
abstract interface class OwnerRepository {
  Stream<List<String>> watchMyStores(String uid);
  Future<String> claim(String uid, String code, {required DateTime now});
  Future<void> setAvailable(String storeId, String productId, bool available);
  Future<void> setPaused(String storeId, bool paused);
  Future<void> saveGcash(String storeId, {PickedImage? qr, required String number,
      required String name, required String storeName});
}
class OwnerScope extends InheritedWidget { static OwnerRepository of(BuildContext c); }
class UnavailableOwnerRepository implements OwnerRepository { const UnavailableOwnerRepository(); }
```

**What the Firestore versions do:**
- `watchOrder`: `doc(id).snapshots()` mapped to `OrderRecord.fromMap`, or `null` when the document doesn't exist.
- `watchMine` runs two listeners and emits `mergeOrders(q1, q2)` once both have answered, then on every change; errors are passed on:
  - Q1: `where('uid', isEqualTo: uid).where('status', whereIn: ['sent','confirmed','preparing','ready'])`
  - Q2: `where('uid', isEqualTo: uid).orderBy('createdAt', descending: true).limit(50)`
- `watchStoreOrders` works the same way:
  - Q1: `where('storeId', isEqualTo: storeId).where('status', whereIn: [current])`
  - Q2: `where('storeId', isEqualTo: storeId).where('updatedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(since))`
- `change`: a transaction that reads the order. If it's missing, or `!stillAsSeen(seen, current)`, it returns an outcome of "changed". Otherwise it writes `tx.update(doc, {...change, 'updatedAt': FieldValue.serverTimestamp()})`.
  - After the transaction: a "changed" outcome throws `OrderException(orderChangedMessage)`.
  - A `FirebaseException`, `TimeoutException` or `SocketException` throws `OrderException(notSavedMessage)`.
- `uploadReceipt`: a transaction that reads the order, then sets `orders/{id}/files/receipt` to `{data: Blob(jpeg), type: 'image/jpeg', w, h, createdAt: serverTimestamp}`. Any failure throws `OrderException(receiptNotSentMessage)`. On success, the in-memory receipt cache for that id is cleared.
- `receipt`: reads the document and returns `Blob.bytes`, or `null`. It's cached by order id.
- `image`: reads `stores/{storeId}/images/{imageId}`, the same way the existing menu-picture loader does, and returns its `Blob` bytes. It's cached by `storeId/imageId`. `PlaceholderStoreRepository.image` returns `null`.
- `normalizeInviteCode`: uppercase it, remove spaces and `-`, then require `^[A-HJ-NP-Z2-9]{8}$`; otherwise return `null`.
- `claim`:
  - A code that doesn't normalize throws `wrongCodeMessage` before any read.
  - A transaction then reads `invites/{code}`. It returns "wrong" when the invite is missing, or when `usedBy` is someone else. When `usedBy == uid` (already linked), it returns the storeId.
  - It returns "expired" when `expiresAt` is before `now`.
  - Otherwise it writes `members/{storeId}_{uid}` = `{storeId, uid, role: 'owner', inviteCode: code, createdAt: serverTimestamp}`, and updates the invite with `{usedBy: uid, usedAt: serverTimestamp}`.
  - After the transaction, the outcome maps to `wrongCodeMessage` or `expiredCodeMessage`. `permission-denied` maps to `wrongCodeMessage`, and other failures to `notLinkedMessage`.
- `setAvailable`: a transaction that reads `stores/{s}/menu/{p}`, then updates `{available, updatedAt: serverTimestamp}`. Failures throw `OwnerException(notSavedMessage)`.
- `setPaused`: the same on `stores/{s}` with `{paused, updatedAt}`.
- `saveGcash`: a transaction that reads `stores/{s}`.
  - With `qr`: create `stores/{s}/images/{newId}` as `{data: Blob, type: 'image/jpeg', w, h, alt: 'GCash QR for $storeName', createdAt}`. Update the store with `{gcash: {qr: {id: newId, w, h, alt}, number, name}, updatedAt}`. Delete the old QR picture if there was one.
  - Without `qr`: keep the store's current `gcash.qr`. If there's none, the outcome becomes `OwnerException(chooseQrMessage)`.

**`FakeOrderRepository` additions** (the existing knobs keep their behaviour):
- `DateTime Function() clock` (default `() => DateTime.utc(2026, 12, 15, 5, 7)`).
- `final receipts = <String, Uint8List>{}`.
- `var failChanges = 0`, `var failUploads = 0`, `var failWatch = false`.
- `var changeCalls = 0`, `var uploadCalls = 0`.
- `void put(String id, Map<String, dynamic> data, {bool notify = true})` seeds or replaces an order. With `notify: false`, listeners don't hear about it until `notify()` is called. This stands in for a change from the other phone that hasn't reached this one yet.
- `void notify()` sends every listener the current data.
- `void storeSets(String id, Map<String, Object?> change)` applies a change as if the other side made it: top-level keys merged, `updatedAt` set to `Timestamp.fromDate(clock())`, then listeners notified.
- **Every `watch*`** emits its current value as soon as it's listened to, then after every change. With `failWatch`, it emits `StateError('offline')`.
  - `watchMine` lists `placed` values with that uid.
  - `watchStoreOrders` lists that store's orders that are current, or whose `updatedAt` ≥ `since`.
- **`change`:**
  1. `changeCalls++`.
  2. If `failChanges > 0`: decrement it and throw `notSavedMessage`.
  3. If `!stillAsSeen`: throw `orderChangedMessage`.
  4. Otherwise apply the change like `storeSets`.
- **`uploadReceipt`:** `uploadCalls++`. If `failUploads > 0`: decrement it and throw `receiptNotSentMessage`. Otherwise store the bytes in `receipts`.

**The other fakes and helpers:**
- `FakeStoreRepository({List<Store> stores = const [], Map<String, List<Product>> menus = const {}, Map<String, Uint8List> images = const {}})`:
  - `setStores(List<Store>)` re-emits the stores.
  - `menuFails` makes `watchMenu` emit an error.
  - The streams behave like `FakeOrderRepository`'s: the current value first, then every change.
- `FakeOwnerRepository`:
  - Its data: `Map<String, List<String>> storesByUid`, `Map<String, ({String storeId, DateTime expiresAt, String? usedBy})> invites`.
  - Recorded writes: `availability` (`'store/product'` → bool), `paused` (storeId → bool), `gcash` (a list of saves).
  - `failNext` and `claimFailsOffline` make the next write fail.
  - It follows the same claim rules as the real one.
- `sample_orders.dart`:
  - `Map<String, dynamic> sampleOrder({String uid = 'user1abc', String storeId = 'drip-and-co', String storeName = 'Drip & Co', String status = 'sent', Map<String, Object?>? payment = const {'state': 'due'}, DateTime? pickupAt, DateTime? createdAt, DateTime? updatedAt, String? reason})`. It has two items (Iced Latte ×1 ₱98, Chicken Rice ×1 ₱88) and `total: 186`. `payment: null` leaves the key out (a part-1 order).
  - `Store sampleStore({bool gcash = true, bool paused = false, bool hours = true})`: Drip & Co with id `drip-and-co`, hours 07–21 daily, address `'12 Rizal St, Manila'`, phone `'09171234567'`, geo `(14.5995, 120.9842)`, prep 15, and `GcashInfo('qr1', '09171234567', 'Juan D.')`.
  - `Uint8List tinyJpeg()`: a 4×4 white JPEG made with `package:image`.
- `test_app.dart`: `Widget testApp({required Widget home, FakeAccountRepository? accounts, StoreRepository? stores, FakeOrderRepository? orders, FakeOwnerRepository? owners, FakeDeviceServices? device, CartStorage? cart, DateTime? now})`. It wraps `AccountScope`, `StoreScope`, `CartScope`, `OrderScope`, `OwnerScope`, `DeviceScope`, `ClockScope(now: () => now ?? DateTime.utc(2026,12,15,2,0), tick: null)` and `MaterialApp(theme: buildQuickServeTheme(), home: home)`.

- [ ] **Step 1: Write the failing tests:**
  - `test/owner_repository_test.dart`, for `normalizeInviteCode`:
    - `' abcd-2345 '` gives `'ABCD2345'`
    - `'ABCD234'`, `'ABCD2340'` (0 isn't in the alphabet) and `'IOIO2345'` give `null`
  - `test/fakes_contract_test.dart`. These pin the behaviour the screens rely on, which the Firestore versions also implement:
    - `watchOrder` emits the current order at once, then again after `storeSets`.
    - `change` with an outdated `seen` throws `OrderException(orderChangedMessage)` and changes nothing.
    - `watchStoreOrders(since: midnight)` keeps a `preparing` order from yesterday and drops a `pickedUp` one from yesterday.
    - The fake owner's `claim` gives `expiredCodeMessage` after expiry, `wrongCodeMessage` once used by someone else, and returns the storeId for the same uid again.
- [ ] **Step 2:** Run `flutter test test/owner_repository_test.dart test/fakes_contract_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the code, and add `image()` to the six test fakes.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze`. Expected: all pass, no issues.

### Task 6: Store cards, store page facts, checkout refusals

**Files:**
- Modify: `lib/widgets/store_card.dart`, `lib/stores/store_screen.dart` (`_Header`), `lib/order/checkout_screen.dart`, `test/stores_test.dart`, `test/store_page_test.dart`, `test/checkout_test.dart`

**What changes:**
- **`StoreCard`:** under the category line, `openStatus(store, ClockScope.nowOf(context))` when it isn't null.
- **The `_Header`** adds:
  - the same status line
  - `'Ready in about ${store.prepMinutes} min'` (only when the store has hours)
  - the address, when not empty, tappable with `Semantics(label: 'Directions to ${store.name}')`, calling `DeviceScope.of(context).openMaps(geo: store.geo, address: store.address)`
  - an `OutlinedButton.icon` 'Call' (only when the phone isn't empty), calling `call(store.phone)`
- **Checkout:**
  - After the existing no-hours `_Callout`, add `"${_store.name} isn't taking orders right now."` when paused, else `"${_store.name} hasn't set up GCash yet, so it can't take orders in the app."` when `gcash == null`. Either one hides "Place order", as no hours already does.
  - Under the total: `"You'll pay with GCash after you place the order."`
- **The checkout test's `_store()` helper** gains `bool gcash = true, bool paused = false`, passing `gcash: GcashInfo(qrImageId: 'qr1', number: '09171234567', name: 'Juan D.')` when true. This keeps the existing tests testing what they tested.

- [ ] **Step 1: Write the failing tests:**
  - **stores_test:** a card for `sampleStore()` inside `ClockScope(now: () => DateTime.utc(2026,12,15,2,0), tick: null)` shows `'Open · closes 9:00 PM'`.
  - **store_page_test:**
    - The header shows `'Open · closes 9:00 PM'`, `'Ready in about 15 min'` and `'12 Rizal St, Manila'`.
    - Tapping the address records `FakeDeviceServices.maps` with the geo.
    - Tapping 'Call' records `'09171234567'`.
    - A store with `phone: ''` has no 'Call'.
  - **checkout_test:**
    - `_store(paused: true)` shows `"Drip & Co isn't taking orders right now."`, with no "Place order" button.
    - `_store(gcash: false)` shows the GCash sentence, with no "Place order" button.
    - The default store shows `"You'll pay with GCash after you place the order."`
- [ ] **Step 2:** Run `flutter test test/stores_test.dart test/store_page_test.dart test/checkout_test.dart`. Expected: the new tests FAIL.
- [ ] **Step 3:** Implement the code.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze`. Expected: all pass, no issues.

### Task 7: Store manager: address, phone, pin, Invite owner

**Files:**
- Create: `Products/lib/details.js`, `Products/test/details.test.mjs`
- Modify: `Products/manage.html`, `Products/app.js`, `Products/README.md`

**Interfaces** (`Products/lib/details.js`):
```js
export const PIN_BOX = { latMin: 4, latMax: 22, lngMin: 116, lngMax: 127 };
export const PIN_FORMAT_ERROR = 'Paste the pin as latitude, longitude.';
export const PIN_PLACE_ERROR = "That pin isn't inside the Philippines. Paste latitude, longitude.";
/** '' or spaces → null; "14.5995, 120.9842" → {lat, lng}; otherwise throws Error(PIN_FORMAT_ERROR or PIN_PLACE_ERROR). */
export function parsePin(text) {}
/** {lat, lng} → "14.5995, 120.9842"; null or undefined → ''. */
export function pinText(geo) {}
export const INVITE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
/** 8 characters: INVITE_ALPHABET[byte % 32] for each of 8 random bytes. */
export function newInviteCode(randomBytes = (n) => crypto.getRandomValues(new Uint8Array(n))) {}
/** {storeId, createdBy: adminUid, expiresAt: new Date(now + 7 days), usedBy: null}; app.js adds createdAt: serverTimestamp(). */
export function inviteDoc(storeId, adminUid, now) {}
```

**The form and the store page:**
- In `manage.html`, new store form fields:
  - `f-address`: `maxlength="200"`, label "Address"
  - `f-phone`: `maxlength="24"`, `inputmode="tel"`, label "Phone"
  - `f-pin`: label "Map pin", hint "Paste from Google Maps, e.g. 14.5995, 120.9842"
- In `app.js`:
  - Opening the form fills the three fields from the store (`pinText`).
  - Saving trims the address and phone. Each non-empty value is saved; an emptied one becomes `deleteField()` when editing, or is left out for a new store, the way `hours` is.
  - `parsePin` errors show with the existing `fieldError($('f-pin'), err.message)`.
- The store's page gets the button "Invite owner" (`id="store-invite"`). It:
  1. writes `setDoc(doc(db, 'invites', code), {...inviteDoc(store.id, auth.currentUser.uid, new Date()), createdAt: serverTimestamp()})`
  2. shows the code in the page's existing dialog style, with "Copy" (`navigator.clipboard.writeText`) and "Valid until {date}" (`toLocaleDateString('en-PH', {day: 'numeric', month: 'short', year: 'numeric'})`)
- In `README.md`: the three fields and the Invite owner flow (the owner then uses Profile → I run a store in the app).

- [ ] **Step 1: Write the failing tests** (`details.test.mjs`):
  - **`parsePin`:**
    - `'14.5995, 120.9842'` and `'14.5995,120.9842'` give `{lat: 14.5995, lng: 120.9842}`
    - `''` gives `null`
    - `'40.7, -74.0'` throws `PIN_PLACE_ERROR`
    - `'abc'` throws `PIN_FORMAT_ERROR`
  - **`pinText`:** round-trips the pin; `pinText(null) === ''`.
  - **`newInviteCode`:** given `() => Uint8Array.from([0, 1, 31, 32, 33, 63, 64, 255])`, it returns `'AB9AB9A9'`. A real call returns 8 characters, all from the alphabet.
  - **`inviteDoc`:** `inviteDoc('drip-and-co', 'admin1', new Date('2026-12-13T00:00:00Z')).expiresAt.toISOString() === '2026-12-20T00:00:00.000Z'`, and `usedBy === null`.
- [ ] **Step 2:** Run `cd Products && node --test "test/*.test.mjs"`. Expected: the new tests FAIL.
- [ ] **Step 3:** Implement the code.
- [ ] **Step 4:** Run the same command. Expected: `# fail 0`.

### Task 8: Bottom bar: Home · Stores · Orders · Profile

**Files:**
- Create: `lib/about/about_page.dart`, `lib/orders/orders_tab.dart`
- Modify: `lib/shell/app_shell.dart`, `lib/account/profile_screen.dart`, `lib/auth/login_screen.dart`, `test/widget_test.dart`, `test/account_flow_test.dart`

**What changes:**
- `enum AppTab { home, stores, orders, account }`.
- The third destination is 'Orders', with icons `Icons.receipt_long_outlined` and `Icons.receipt_long_rounded`, and the tab's child is `const OrdersTab()`.
- **`AboutPage`:** `Scaffold(appBar: AppBar(title: const Text('About QuickServe')), body: Stack(children: [const Positioned.fill(child: PaperBackdrop()), const AboutScreen()]))`.
- **Profile:** after "Security", add `SectionHeading('More')` and `_CardRows(child: _ActionRow(icon: Icons.info_outline_rounded, label: 'About QuickServe', onTap: push AboutPage))`.
- **LoginScreen:** under the "New here?" row, a `TextButton` 'About QuickServe' that pushes `AboutPage`.
- **`OrdersTab`** for this task: `PageFrame` with a list and `PageHeader(title: 'Orders', subtitle: 'Your current and past orders.')`.
  - A guest sees the text "Log in to see your orders" and a `FilledButton` 'Log in' that calls `AppShell.showTab(AppTab.account)`.
  - A signed-in person sees nothing more yet (Task 10).

- [ ] **Step 1: Write the failing tests**, changing the existing tests exactly as follows:
  - `widget_test.dart` line 46: the label list becomes `['Home', 'Stores', 'Orders', 'Log In']`.
  - Lines 110–112: `openTab('Orders')` expects `OrdersTab` and `'Log in to see your orders'`.
  - Lines 175–186: use 'Orders' and `OrdersTab` in place of 'About app' and `AboutScreen`.
  - New: tapping 'Log in' on the Orders tab shows `LoginScreen`.
  - `account_flow_test.dart`, new:
    - Profile shows 'About QuickServe'; tapping it shows `AboutPage` with 'Version'.
    - The Log In screen's 'About QuickServe' does the same.
- [ ] **Step 2:** Run `flutter test test/widget_test.dart test/account_flow_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the code.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze`. Expected: all pass, no issues.

### Task 9: The tracking screen and the Pay card

**Files:**
- Create: `lib/orders/order_parts.dart`, `lib/orders/order_track_screen.dart`, `lib/orders/pay_card.dart`, `test/order_track_test.dart`
- Modify:
  - `lib/order/checkout_screen.dart`: push `OrderTrackScreen(orderId: id, fromCheckout: true, note: <the existing note>, now: widget.now)` with `pushReplacement` in place of `OrderSentScreen.fromOrder`, and delete `OrderSentScreen` and `_SummaryRow` if nothing else uses them.
  - `test/checkout_test.dart`: only if a test referred to `OrderSentScreen` by type. The text assertions `'Order sent to Drip & Co'` and the 'Done' tap stay as they are.

**Interfaces:**
```dart
// lib/orders/order_parts.dart
class StatusChip extends StatelessWidget { const StatusChip(this.label); }
class OrderSteps extends StatelessWidget { const OrderSteps({required this.current}); } // labels: Sent, Payment confirmed, Preparing, Ready for pickup, Picked up
class OrderItemsSummary extends StatelessWidget { const OrderItemsSummary(this.order); } // "Iced Latte × 1 … ₱98", details line, then Total
// lib/orders/order_track_screen.dart
class OrderTrackScreen extends StatefulWidget {
  const OrderTrackScreen({super.key, required this.orderId, this.fromCheckout = false,
      this.note, this.now});
  final DateTime Function()? now;   // when set, used instead of ClockScope (checkout's clock)
}
// lib/orders/pay_card.dart
class PayCard extends StatefulWidget {
  const PayCard({super.key, required this.order, required this.store}); // store may be null
}
```

**The screen, top to bottom:**
1. the `note` banner (if any)
2. the `headline`
3. the code, as large text, and 'Show this at the counter'
4. `PayCard`, when `canPay` or the payment is `checking` and the status is `sent`
5. `OrderSteps`, unless the order is declined or cancelled
6. when declined: `'“${reason}”'`, then `'If you paid, ${storeName} will send it back by GCash. Call them if it doesn't arrive.'`
7. `'Pickup: ${pickupLabel(...)}'`
8. the store block: the name; the address with 'Get directions', when it isn't empty; 'Call store', when there's a phone
9. `OrderItemsSummary`
10. the actions:
    - 'Cancel order' when `canCancel`
    - 'Order again' when `!isCurrent` and the store is in the list (Task 11 makes it work; until then it isn't shown)
    - 'Done' when `fromCheckout` (`Navigator.pop`)

**Where the data comes from:**
- The order: `StreamBuilder` on `OrderScope.of(context).watchOrder(orderId)`. "Try again" re-subscribes.
  - Waiting: the static text 'Loading your order…'.
  - An error or `null`: `"Couldn't load this order. Check your connection."` with 'Try again'.
- The store: `watchStores()` with `initialData: storesInHand(repository)`, found by `order.storeId`.

**Cancel:**
- `showDialog`: title 'Cancel this order?'.
- When the payment is `checking`, the content is `"You've sent a payment. ${storeName} will need to send it back; call them."`.
- The buttons are 'Keep order' and 'Cancel order'. Confirming calls `change(order, order.cancelChange())`, and an `OrderException` shows its message in a SnackBar.

**The PayCard:**
- When `store == null`: 'Loading payment details…'.
- When `store.gcash == null`: `"${storeName} hasn't set up GCash. Call them about paying."`.
- When `checking`: `'Payment sent. ${storeName} is checking it.'`, plus the receipt thumbnail from `receipt(id)`.
- Otherwise (`due`, or `rejected`):
  - When rejected, first: `"${storeName} couldn't find your payment: ${paymentNote}. Send the receipt again."`.
  - The title: `'Pay ${pesos(total)} to ${storeName} with GCash'`.
  - The QR from `StoreScope.of(context).image(storeId, gcash.qrImageId)`.
  - `'${gcash.name} · ${formatPhone(gcash.number)}'`.
  - 'Save QR to Photos': `saveImage(bytes, 'gcash-qr-$storeId')`. The SnackBar says 'Saved to Photos. In GCash, tap Pay QR, then Upload QR.', or on false "Couldn't save the QR. Use Copy number instead.".
  - 'Copy number': `copy(number)`, then the SnackBar 'Number copied'.
  - 'Add receipt' ('Change receipt' once one is chosen): `pickImage()`. A `PictureTooBigException` shows `pictureTooBigMessage`.
  - The chosen receipt's thumbnail.
  - A `TextField` labelled 'Reference number (optional)'.
  - 'Send proof' (disabled until a receipt is chosen, and while sending):
    - With spaces removed, a reference that isn't empty and doesn't match `^\d{1,13}$` shows the field error 'Digits only, up to 13'.
    - Otherwise: `await uploadReceipt(id, picture)`, then `await change(order, order.sendProofChange(refOrNull))`.
    - An `OrderException` shows its message under the button, and the chosen receipt stays.

- [ ] **Step 1: Write the failing tests** (`test/order_track_test.dart`, using `testApp`, `sampleOrder`, `sampleStore` and `FakeStoreRepository(images: {'drip-and-co/qr1': tinyJpeg()})`, with `now` Tue 10:00 Manila):
  1. `shows the code, the headline and the steps`: `pickupCode('o1')` is shown with 'Show this at the counter' and 'Order sent to Drip & Co', and 'Sent' is highlighted (tests check `OrderSteps.current == 0`).
  2. `the Pay card shows the amount, QR, name and number`: 'Pay ₱186 to Drip & Co with GCash', an `Image` widget, and 'Juan D. · 0917 123 4567'.
  3. `Save QR to Photos and Copy number use the phone`: `device.saved` has the key `'gcash-qr-drip-and-co'`, `device.copied == ['09171234567']`, and both SnackBars show.
  4. `sending proof uploads the receipt, then marks the payment checking`: with `nextPick` set, Add receipt, then enter ref '1234 5678 90123', then Send proof. `receipts['o1']` exists, `placed['o1']['payment'] == {'state': 'checking', 'ref': '1234567890123'}`, and 'Payment sent. Drip & Co is checking it.' shows.
  5. `a reference with letters is refused`: 'Digits only, up to 13' shows, and `uploadCalls == 0`.
  6. `a failed upload keeps the receipt and the state`: with `failUploads = 1`, the receipt-not-sent message shows, the receipt thumbnail is still there, the payment is still `due`, and pressing Send proof again succeeds.
  7. `a too-big picture says so`: with `pickTooBig`, `pictureTooBigMessage` shows.
  8. `a rejected payment says why and shows the Pay card again`: the store sets `{payment: {state: 'rejected', note: 'Amount was ₱100'}}`, and the sentence plus 'Pay ₱186…' show.
  9. `the store's changes show live`: `storeSets` to confirmed, then preparing, gives 'Drip & Co is preparing your order' and step 2, without reopening the screen.
  10. `declined shows the reason and the refund line; cancelled says so`
  11. `cancel asks first, then cancels`: after a receipt was sent, the dialog has the refund sentence. Keep order leaves it `sent`; Cancel order makes it `cancelled` and shows 'You cancelled this order.'
  12. `no Cancel once payment is confirmed`
  13. `Get directions and Call store use the phone`
  14. `a load error offers Try again`: with `failWatch`, the error text shows; then `failWatch = false`, Try again, and the headline shows.
  15. `a part-1 order (no payment) can be paid`: `sampleOrder(payment: null)` shows the Pay card.
  - In `checkout_test.dart`, the existing tests that expect 'Order sent to Drip & Co' and 'Done' still pass. The retry test still finds 'This order had already reached Drip & Co, as shown here.'
- [ ] **Step 2:** Run `flutter test test/order_track_test.dart test/checkout_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the code.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze`. Expected: all pass, no issues.

### Task 10: Orders tab list, and Home order cards

**Files:**
- Create: `lib/orders/order_row.dart`, `lib/orders/active_order_cards.dart`, `test/orders_tab_test.dart`, `test/home_orders_test.dart`
- Modify: `lib/orders/orders_tab.dart`, `lib/home/home_screen.dart` (put `const ActiveOrderCards()` right above `const CurrentOrderCard()`)

**Interfaces:**
- `OrderRow({required OrderRecord order, required DateTime now, VoidCallback? onTap})` shows:
  - `'${order.code} · ${order.storeName}'`
  - `'${order.itemCount} items · ${pesos(order.total)}'` ('1 item' when there's one)
  - `pickupShort(order.pickupAt, now)`
  - `StatusChip(order.customerChip)`
- `ActiveOrderCards()`: signed in only. It listens to `watchMine(uid)` and shows a card for every order that `isCurrent`, plus declined orders whose `updatedAt` is less than 24 hours before `now`, soonest pickup first. Each card has the title `'${code} · ${storeName}'` and the line `'${customerChip} · ${pickupShort}'`, and tapping it pushes `OrderTrackScreen(orderId:)`.
- **`OrdersTab`, signed in:**
  - Sections 'Current' (sorted by `pickupAt` ascending) and 'Past' (by `createdAt` descending, with `null` last).
  - Empty: 'No orders yet. Your orders will show here.' with a `FilledButton` 'Browse stores' that calls `AppShell.showTab(AppTab.stores)`.
  - Error: "Couldn't load your orders. Check your connection." with 'Try again'.

- [ ] **Step 1: Write the failing tests:**
  - **orders_tab_test** (signed in as `user1abc`):
    - 2 current orders (pickup 3:00 PM and 1:00 PM) and 3 past ones: 'Current' lists the 1:00 PM order first, and 'Past' lists the newest `createdAt` first.
    - A row shows the code, 'Drip & Co', '2 items · ₱186', '1:00 PM' and the chip. Tapping it shows `OrderTrackScreen`.
    - Empty: the sentence shows, and 'Browse stores' switches to the Stores tab.
    - A part-1 order shows 'Waiting for payment'.
    - `failWatch` shows the error with 'Try again'.
  - **home_orders_test:**
    - A `preparing` order with id `'order1'` and `pickupAt: DateTime.utc(2026,12,15,6,30)` (Tue 2:30 PM Manila) shows 'C614 · Drip & Co' and 'Preparing · 2:30 PM'.
    - An order declined 23 hours before `now` shows; one declined 25 hours before doesn't.
    - A guest sees no order cards.
    - The order being built (part 1's card) is still below.
- [ ] **Step 2:** Run `flutter test test/orders_tab_test.dart test/home_orders_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the code.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze`. Expected: all pass, no issues.

### Task 11: Order again

**Files:**
- Create: `lib/order/start_new_dialog.dart`, `lib/orders/order_again.dart`, `test/order_again_test.dart`
- Modify:
  - `lib/order/product_sheet.dart`: `_askStartNew` is replaced by `confirmStartNew`. Same texts: title 'Start a new order?', content `'You have an order from $current. Starting one from $next removes it.'`, buttons `'Keep $current order'` and 'Start new order'.
  - `lib/orders/order_track_screen.dart`: show 'Order again'.

**Interfaces:**
```dart
Future<bool> confirmStartNew(BuildContext context, {required String current, required String next});
enum LeftOutReason { soldOut, gone, optionsChanged, full }
@immutable class RebuiltOrder {
  const RebuiltOrder(this.lines, this.leftOut);
  final List<OrderLine> lines;
  final List<(String name, LeftOutReason why)> leftOut;
}
/// Each item becomes an OrderLine (new id from newLineId; basePrice = item.unitPrice;
/// size, choices, addons, note, qty copied), then reprice(...) decides it:
/// ok → its `live` line (today's prices); soldOut / gone / optionsChanged → leftOut.
RebuiltOrder rebuildLines(OrderRecord order, Store store, List<Product> menu,
    {required String Function() newLineId});
/// 'Added 3 items.' / 'Added 1 item.' (sum of qty)
/// + ' Left out: Iced Latte (sold out), Ham Roll (no longer on the menu).'
/// or 'None of these items are available right now.' when nothing was added.
String orderAgainMessage(int addedQty, List<(String, LeftOutReason)> leftOut);
Future<void> orderAgain(BuildContext context, OrderRecord order, Store store);
```

**What `orderAgain` does:**
1. `await StoreScope.of(context).watchMenu(store.id).first.timeout(15 s)`. On failure, the SnackBar says "Couldn't load the menu. Check your connection and try again.".
2. `rebuildLines`, with `var n = 0;` and `newLineId: () => '${DateTime.now().microsecondsSinceEpoch}-${n++}'`, so lines made in the same microsecond still get different ids. With no lines: SnackBar 'None of these items are available right now.', and stop.
3. If `cart.hasOrderElsewhere(store.id)`: `confirmStartNew(current: draft.storeName, next: store.name)`. If that's false, stop with the cart unchanged; if true, `startNew` with the first line.
4. Add each line while `cart.canAdd(line)`; a line that doesn't fit is left out as `full`.
5. Push `OrderScreen(store: store)`, then show the message in a SnackBar.

The reason labels are '(sold out)', '(no longer on the menu)', '(options changed)' and '(your order is full)'.

- [ ] **Step 1: Write the failing tests:**
  - **`rebuildLines`:**
    - All available, with the latte's price raised to 105: 2 lines, and the latte line's `unitPrice` is 105.
    - Latte sold out: 1 line, and leftOut is `[('Iced Latte', soldOut)]`.
    - Chicken Rice missing from the menu: `gone`.
    - A saved size 'Large' when the product now has only 'Medium': `optionsChanged`.
    - A saved add-on the store no longer has: `optionsChanged`.
  - **`orderAgainMessage`:** the three shapes exactly.
  - **Widgets:**
    - With an empty cart, 'Order again' fills the cart and shows `OrderScreen` plus 'Added 2 items.'
    - With another store's unsent order, the dialog appears; 'Keep … order' leaves the cart unchanged.
    - When everything is sold out, the none-available message shows and the cart is unchanged.
    - `menuFails` shows the menu message.
    - The existing `product_sheet_test.dart` "Start a new order?" tests still pass unchanged.
- [ ] **Step 2:** Run `flutter test test/order_again_test.dart test/product_sheet_test.dart`. Expected: the new tests FAIL.
- [ ] **Step 3:** Implement the code.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze`. Expected: all pass, no issues.

### Task 12: Linking an owner, the store screen frame, Home owner cards

**Files:**
- Create: `lib/store_side/link_store_sheet.dart`, `lib/store_side/store_side_screen.dart`, `lib/store_side/owner_store_cards.dart`, `test/store_side_test.dart`
- Modify:
  - `lib/account/profile_screen.dart`: a 'Your store' section before 'More'.
  - `lib/home/home_screen.dart`: put `const OwnerStoreCards()` above `ActiveOrderCards`.

**Interfaces:**
- `Future<void> showLinkStoreSheet(BuildContext context)`: a sheet with the title 'Link your store', the text 'Enter the code QuickServe gave you.', a `TextField` labelled 'Store code', and a `FilledButton` 'Link store'.
  - It calls `OwnerScope.of(context).claim(uid, text, now: ClockScope.nowOf(context))`.
  - Success: the sheet closes and the SnackBar says 'Linked to {store name}' (the name from `watchStores`, or the id if the store isn't loaded).
  - An `OwnerException` shows its message under the field.
- `StoreSideScreen({required String storeId})`:
  - `Scaffold` with `AppBar(title: Text(storeName))`.
  - A `NavigationBar` with 'Orders', 'Menu' and 'Settings'.
  - The body is an `IndexedStack` of three `SizedBox.shrink()`s, which Tasks 13 and 14 replace.
- **Profile, 'Your store':**
  - With no stores: `_ActionRow(icon: Icons.storefront_outlined, label: 'I run a store', onTap: showLinkStoreSheet)`.
  - Otherwise, one row per store: the store's name and 'Open store screen', which pushes `StoreSideScreen`.
- `OwnerStoreCards()`: signed in only. One card per owned store shows the name, a count text, and a `TextButton` 'Open store screen'.
  - The count text is '{n} new orders' ('1 new order', 'No new orders'), where n counts `status == sent` in `watchStoreOrders(storeId, manilaMidnight(now))`.

- [ ] **Step 1: Write the failing tests** (`test/store_side_test.dart`):
  - The invite `ABCD2345` is valid for `drip-and-co`. Profile → I run a store → type 'abcd-2345' → Link store gives the SnackBar 'Linked to Drip & Co', and the row 'Open store screen' appears.
  - A wrong code shows `wrongCodeMessage`; an expired one shows `expiredCodeMessage`.
  - Open store screen shows the AppBar 'Drip & Co' and the three tabs.
  - Home with 2 `sent` orders and 1 `preparing` order shows 'Drip & Co' and '2 new orders'; with none, 'No new orders'.
- [ ] **Step 2:** Run `flutter test test/store_side_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the code.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze`. Expected: all pass, no issues.

### Task 13: The store's Orders board and order screen

**Files:**
- Create: `lib/store_side/orders_board.dart`, `lib/store_side/store_order_screen.dart`, `lib/store_side/reason_sheet.dart`, `test/orders_board_test.dart`
- Modify: `lib/store_side/store_side_screen.dart` (Orders tab, and the badge on its destination: `Badge(isLabelVisible: n > 0, label: Text('$n'))`)

**Interfaces:**
```dart
class OrdersBoard extends StatefulWidget {
  const OrdersBoard({super.key, required this.storeId, this.onNeedsAction});
  final ValueChanged<int>? onNeedsAction;   // count of sent + checking
}
class StoreOrderScreen extends StatefulWidget { const StoreOrderScreen({super.key, required this.orderId}); }
/// Null when dismissed. Validates 1–120 characters ('Give a reason (up to 120 characters)').
Future<String?> askReason(BuildContext context, {required String title, List<String> quickPicks = const []});
```

**The board:**
- It subscribes to `watchStoreOrders(storeId, manilaMidnight(now))`, and subscribes again when `manilaMidnight(ClockScope.nowOf(context))` changes.
- **Sections**, each hidden when empty:
  - 'New' (`sent`), 'To prepare' (`confirmed`), 'Preparing', 'Ready': each by `pickupAt` ascending.
  - 'Done today' (`pickedUp`, `declined` or `cancelled`, with `updatedAt` ≥ midnight): by `updatedAt` descending.
- A card shows `'${code} · ${customerName}'`, `pickupShort`, `'${itemCount} items · ${pesos(total)}'` and `StatusChip(storeChip)`.
- **Empty:** 'No orders right now. New orders ring while this screen is open.'
- **Search:** a `TextField` with the hint 'Find by pickup code' keeps the cards whose `code` starts with the trimmed, uppercased text.
- **The ring:**
  - The first emission records each id's status and payment, and doesn't ring.
  - Each later emission rings once (`DeviceScope.of(context).ring()`) if it has a new id with status `sent`, or an id whose payment became `checking`.
- **The store's order screen** follows `watchOrder(orderId)` and shows:
  - the customer's name, and the phone with a 'Call' button
  - `'Pickup: ${pickupLabel}'`
  - each item: name × qty, the details (size, choices, add-ons, note) and the line total, then the Total
  - a box with `'Amount to check in GCash: ${pesos(total)}'`, the receipt from `receipt(id)` (tap to enlarge in a dialog), and `'Reference: ${ref}'` or 'No reference number'
- **The buttons**, each calling `change(order, order.<x>Change(...))`. A failure shows the `OrderException` message in a SnackBar.

  | State | Buttons |
  |---|---|
  | sent + due | text "Waiting for the customer's payment.", then 'Decline order' |
  | sent + checking | 'Payment received', 'Payment not found' (`askReason(title: "Why couldn't you find the payment?")`), 'Decline order' |
  | sent + rejected | text 'Waiting for the customer to send the receipt again.', then 'Decline order' |
  | confirmed | 'Start preparing', 'Decline order' |
  | preparing | 'Ready for pickup', 'Decline order' |
  | ready | 'Picked up', 'Decline order' |

  'Decline order' uses `askReason(title: 'Why are you declining?', quickPicks: ['Sold out', 'Too busy', 'Store closed', 'Not picked up'])`.

- [ ] **Step 1: Write the failing tests** (`test/orders_board_test.dart`, with `now` set to Tue 15 Dec 2026 10:00 Manila unless stated):
  1. `sections and order`: one order in each state appears under the right heading. Two `sent` orders are listed by pickup time.
  2. `Done today starts at Manila midnight`: with `now` = Tue 00:30 Manila (`DateTime.utc(2026,12,14,16,30)`), an order picked up at Mon 23:50 Manila isn't listed, and one picked up at Tue 00:10 is.
  3. `a new order rings once; a receipt arriving rings; orders already there don't`: `device.rings` goes 0, then 1 after `put` of a new sent order, then 2 after that order's payment becomes `checking`.
  4. `the badge counts orders with a receipt waiting`
  5. `search by code`: typing the first two characters of one order's code leaves only that card.
  6. `the order screen shows what to check`: 'Amount to check in GCash: ₱186', the receipt `Image`, 'Reference: 1234567890123', and the items.
  7. `Payment received confirms; Start preparing, Ready for pickup, Picked up move it along`: the statuses go confirmed, preparing, ready, pickedUp, and the payment becomes `received`.
  8. `Payment not found asks for a reason and rejects`: the reason 'Amount was ₱100' becomes `payment.note`.
  9. `Decline offers quick reasons`: tapping 'Too busy', then Send, gives `status == declined` and `reason == 'Too busy'`. An empty typed reason shows 'Give a reason (up to 120 characters)'.
  10. `a failed change says so and nothing moves`: with `failChanges = 1`, `notSavedMessage` shows and the status is unchanged.
  11. `when the customer cancelled first, the owner is told`: the screen shows a `sent` + `checking` order. Call `orders.put('o1', <same order with status 'cancelled'>, notify: false)`, then tap 'Payment received'. `orderChangedMessage` shows and the status is still `cancelled`. Then `orders.notify()`, and the screen shows the 'Cancelled' chip with no buttons.
- [ ] **Step 2:** Run `flutter test test/orders_board_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the code.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze`. Expected: all pass, no issues.

### Task 14: The store's Menu and Settings tabs

**Files:**
- Create: `lib/store_side/menu_switches.dart`, `lib/store_side/store_settings.dart`, `test/store_settings_test.dart`
- Modify: `lib/store_side/store_side_screen.dart` (the Menu and Settings tabs)

**What they show:**
- **`MenuSwitches({required String storeId})`:**
  - `watchMenu(storeId)`, grouped under section headings in menu order.
  - One `SwitchListTile` per product: title = product name, subtitle 'Available'.
  - A flip shows at once (a local override), then calls `setAvailable`. On `OwnerException`, it flips back and the SnackBar shows the message.
- **`StoreSettings({required String storeId})`:**
  - The 'GCash' heading.
  - The QR preview, or 'No QR yet', with an `OutlinedButton` 'Choose QR picture' ('Change QR picture' once there is one), which calls `pickImage`.
  - A `TextField` 'GCash number' (digits; error 'Enter the 11-digit GCash number, starting with 09').
  - A `TextField` 'Name on GCash' (error 'Enter the name GCash shows (up to 60 characters)').
  - A `FilledButton` 'Save GCash details', which calls `saveGcash(...)`. The SnackBar says 'GCash details saved'.
  - With no QR on the first save, it shows `chooseQrMessage`.
  - Then the 'Pause orders' heading: a `SwitchListTile` 'Pause orders' with the subtitle 'New orders are turned away until you switch this off.', which calls `setPaused`.

- [ ] **Step 1: Write the failing tests:**
  - **The menu:**
    - Products are grouped by section.
    - Flipping Iced Latte records `availability['drip-and-co/latte'] == false`.
    - With `failNext`, the not-saved SnackBar shows and the switch is back on.
  - **Pause:** the switch records `paused['drip-and-co'] == true`, and the sentence shows.
  - **GCash, first time:**
    - Without a QR, 'Save GCash details' shows `chooseQrMessage`.
    - With a picked QR, the number '09171234567' and the name 'Juan D.', the save is recorded and 'GCash details saved' shows.
    - The number '0917123' shows the number error, and nothing is saved.
  - **GCash already set:** changing only the name saves with `qr == null`.
- [ ] **Step 2:** Run `flutter test test/store_settings_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the code.
- [ ] **Step 4:** Run `flutter test` and `flutter analyze`. Expected: all pass, no issues.

### Task 15: Check everything, deploy, build, phone check

- [ ] **Step 1: Run every check:**
  - `flutter test` gives `All tests passed!`.
  - `flutter analyze` gives `No issues found!`.
  - `cd Products && node --test "test/*.test.mjs"` gives `# fail 0`.
  - The rules tests (Task 3's command) give `# fail 0`.
- [ ] **Step 2: Write `firestore.indexes.json`:** the five indexes from spec section 7, each `{"collectionGroup": …, "queryScope": "COLLECTION", "density": "SPARSE_ANY", "multikey": false, "fields": [{"fieldPath": …, "order": "ASCENDING" | "DESCENDING"}, …]}`. Keep `"fieldOverrides": []`.
- [ ] **Step 3: Ask the user, in one question,** for permission to read the live indexes, deploy the rules, then deploy the indexes. Then:
  1. Run `npx --yes firebase-tools firestore:indexes --database default --project quick-serve-7ec9c` (read-only). If it lists indexes that aren't in our file, add them to the file, so nothing is removed.
  2. Run `npx --yes firebase-tools deploy --only firestore:rules --project quick-serve-7ec9c`. Expected: `released rules` and `Deploy complete!`.
  3. Run `npx --yes firebase-tools deploy --only firestore:indexes --project quick-serve-7ec9c --non-interactive`.
     - Expected: `Deploy complete!`.
     - If it fails (for example, Enterprise rejects one index), report the exact error. The app still works without indexes, only slower as orders grow, so this doesn't block the phone check.
  4. Read-only check with the scratchpad `peek/` SDK: the stores can be read, and a logged-out `get` of `orders/x` is refused.
- [ ] **Step 4:** Run `flutter build apk --release`. Expected: `√ Built build\app\outputs\flutter-apk\app-release.apk`. Report the path and size.
- [ ] **Step 5: Give the user this phone checklist.** One account can be both owner and customer.
  1. **Install the new APK.** The old one can no longer send orders once the new rules are live.
  2. **Store manager:** Drip & Co → Edit. Add the address, phone and map pin, then Save. Click "Invite owner" and copy the code.
  3. **App:** Profile → I run a store → enter the code. Expect "Linked to Drip & Co".
  4. **Home:** on the Drip & Co card, tap Open store screen → Settings. Choose the GCash QR picture, type the number and the name, then Save. Turn the media volume up for the chime.
  5. **Stores → Drip & Co:** check "Open · closes 9:00 PM", the address (tap: Maps opens) and Call.
  6. **Order something → Checkout:** check the line "You'll pay with GCash after you place the order." Tap Place order. Check the code, Sent, and the Pay card with the QR.
  7. **Pay card:** Save QR to Photos (it's in Photos), Copy number, then Add receipt (any screenshot), and Send proof. Expect "Payment sent. Drip & Co is checking it."
  8. **Store screen → the order:** keep the store screen open when the receipt arrives; it chimes. Tap Payment received, Start preparing, Ready for pickup, then Picked up. Watch the customer's screen follow each step (Orders tab → the order).
  9. **More checks:**
     - Cancel an order before paying.
     - On another, tap "Payment not found" with a reason. The customer sees it and sends the receipt again.
     - Decline one with "Too busy".
  10. **Orders tab:** Current and Past. On a finished order, tap Order again.
  11. **Settings → Pause orders:** checkout now refuses. Switch it off again.
- [ ] **Step 6:** After the user confirms the phone check, tick M4, M5, M6, M7, M8, MD1 and MD3 in `docs/2026-12-13-app-review.md`.
