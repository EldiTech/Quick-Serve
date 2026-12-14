# Order flow part 1 (M1–M3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A customer customizes a product, keeps one order per shop on the phone, and sends it with a valid pickup time as an `orders/{id}` document with status `sent`.

**Architecture:** Pure Dart models and rules (choice groups, add-on fit, order draft and pricing, pickup slots) under `lib/order/`, each unit-tested. A `CartScope` (InheritedNotifier over a `CartController`) and an `OrderScope` (the order repository) follow the app's `StoreScope` / `AccountScope` pattern, with in-memory fakes for tests. The store manager gets pure helpers in `Products/lib/choices.js` (node-tested) and new form fields.

**Tech Stack:** Flutter 3.50 / Dart ^3.14, `material_ui`, `cloud_firestore`, `firebase_auth`, new `shared_preferences`; store manager in plain ES modules with `node --test`.

**Spec:** [docs/superpowers/specs/2026-12-13-order-flow-m1-m3-design.md](../specs/2026-12-13-order-flow-m1-m3-design.md)

## Global Constraints

- This folder is **not a git repo**: there are no commit steps. Each task ends with its tests green and `flutter analyze` clean.
- Money is whole pesos (`int`), shown with `pesos()` from `lib/stores/product_data.dart` (`₱1,250`).
- All pickup times are Philippine time, UTC+8, no daylight saving, **whatever the phone's time zone**.
- Defaults: `prepMinutes` 15, `leadDays` 0. Slots every 15 min, the last one 30 min before closing, days from today + `leadDays` up to 7 days after that.
- Note to the store: at most 120 characters. Quantity per line: 1–20.
- Copy is fixed by the spec: "Add to order · ₱98", "Update item · ₱98", "Sold out", "2 items · ₱186 · View order", "Your order · 2", "You have an order from {store}", "Start a new order?", "Not sent yet. Your order is saved. Check your connection and try again.", "Order sent to {store}", "{store} hasn't set its pickup hours yet, so it can't take orders in the app.", "Prices updated", "Remove sold-out items".
- Category names are exactly `Food` and `Beverages` (as in the live data).
- Follow existing patterns: `Brand.text(...)`, `Brand` colours, `showModalBottomSheet` with `showDragHandle`, `useSafeArea`, 48-point tap targets, `Semantics` labels on icon-only buttons.
- `QuickServeApp()` must still build with no arguments (tests call `const QuickServeApp()`).
- Deploying `firestore.rules` is outward-facing: **ask the user first**.

## Review Focus

1. **A phone not set to Philippine time, around midnight.** At 00:30 Manila (16:30 UTC the previous day), "today" is the Manila date and the slots belong to it. Test in Task 5.
2. **A saved order from an older build, or a corrupted one.** The app starts with an empty order instead of crashing. Test in Task 4.
3. **The menu changes between adding and checking out** (sold out, price changed, an option or add-on removed). The line is flagged, the total uses live prices, and checkout is blocked until it's fixed. Tests in Task 3 and Task 8.
4. **The connection drops during Place order, then the customer retries.** Exactly one order exists, under the same id. Tests in Task 10.
5. **Logging in at Place order with a profile that has no phone.** The order is untouched, the name is filled in, and the phone message blocks sending. Test in Task 10.

---

### Task 1: Read choice groups and pickup settings from the database

**Files:**
- Modify: `lib/stores/product_data.dart`, `lib/stores/store_data.dart`
- Test: `test/order_data_test.dart`

**Interfaces:**
- Produces:
  - `class ChoiceOption { const ChoiceOption(String name, int price, {bool isDefault = false}); final String name; final int price; final bool isDefault; }`
  - `class ChoiceGroup { const ChoiceGroup({required String name, int min = 0, int max = 1, List<ChoiceOption> options = const []}); bool get required => min >= 1; bool get single => max == 1; }`
  - `Product.choiceGroups: List<ChoiceGroup>`: every `optionGroups` entry except `Size`, in stored order. Groups with no options or no name are dropped. `max` is clamped to the range 1 to the number of options. `default: true` maps to `isDefault`.
  - `class OpenHours { const OpenHours(int open, int close); final int open; final int close; }`: minutes after midnight.
  - `Store.hours: Map<int, OpenHours>?`, keyed by `DateTime.weekday` (1 = Mon … 7 = Sun), read from `hours: {mon: {open: '08:00', close: '21:00'}, …}`. A day with a bad time, or with close ≤ open, is dropped. `null` when the field is missing or no day is valid.
  - `Store.prepMinutes: int` (missing or < 1 → 15) and `Store.leadDays: int` (missing or < 0 → 0).
  - `Store.forCategory` copies `hours`, `prepMinutes` and `leadDays`.

- [ ] **Step 1: Write the failing tests**

```dart
test('choice groups: all but Size, in order, with defaults', () {
  final p = Product.fromMap('x', {'name': 'Latte', 'price': 89, 'optionGroups': [
    {'name': 'Size', 'min': 1, 'max': 1, 'options': [{'name': 'Medium', 'price': 89}]},
    {'name': 'Sugar', 'min': 1, 'max': 1, 'options': [
      {'name': '0%', 'price': 0}, {'name': '50%', 'price': 0, 'default': true}]},
    {'name': 'Extras', 'min': 0, 'max': 9, 'options': [{'name': 'Shot', 'price': 20}]},
    {'name': 'Empty', 'options': []},
  ]});
  expect(p.sizes.single.name, 'Medium');
  expect(p.choiceGroups.map((g) => g.name), ['Sugar', 'Extras']);
  expect(p.choiceGroups[0].required, isTrue);
  expect(p.choiceGroups[0].options[1].isDefault, isTrue);
  expect(p.choiceGroups[1].max, 1); // clamped to its 1 option
});

test('store pickup settings: hours by weekday, defaults, bad days dropped', () {
  final s = Store.fromMap('w', {'name': 'West Side', 'leadDays': 1, 'hours': {
    'mon': {'open': '08:00', 'close': '21:00'},
    'tue': {'open': '21:00', 'close': '08:00'}, // close before open: dropped
    'wed': {'open': 'noon', 'close': '20:00'},   // bad time: dropped
  }});
  expect(s.hours!.keys, [DateTime.monday]);
  expect(s.hours![DateTime.monday]!.open, 480);
  expect(s.hours![DateTime.monday]!.close, 1260);
  expect(s.prepMinutes, 15);
  expect(s.leadDays, 1);
  expect(Store.fromMap('n', {'name': 'N'}).hours, isNull);
  expect(Store.fromMap('n', {'name': 'N', 'prepMinutes': 0, 'leadDays': -2}).prepMinutes, 15);
  expect(s.forCategory('Food').leadDays, 1);
});
```

- [ ] **Step 2: Run it and see it fail.** Run: `flutter test test/order_data_test.dart`. Expected: FAIL (no `choiceGroups` / `hours`).
- [ ] **Step 3: Implement the fields and their parsing as described in Interfaces.** Times parse with `^([01]\d|2[0-3]):([0-5]\d)$`.
- [ ] **Step 4: Run the tests.** Run: `flutter test test/order_data_test.dart test/store_page_test.dart test/stores_test.dart`. Expected: all PASS.

---

### Task 2: Which add-ons an item gets

**Files:**
- Create: `lib/order/fit.dart`
- Test: `test/order_fit_test.dart`

**Interfaces:**
- Consumes: `Store`, `Product`, `Addon`.
- Produces:
  - `String? itemKind(Store store, Product product)`: `store.sectionCategories[product.section]`. If the section is unfiled, the store's only category when it has exactly one (`store.categories.single`, else `store.category` when `categories` is empty and `category` is `Food` or `Beverages`). Otherwise `null`.
  - `List<Addon> addonsFor(Store store, Product product, Set<String> menuSections)`: the spec's three rules, checked in order, keeping the store's add-on order. Group name `''` counts as unfiled. **Always pass the whole store, never `store.forCategory(...)`**, whose add-on list is already cut down.

- [ ] **Step 1: Write the failing tests** using the live data's shapes:

```dart
const drip = Store('Drip & Co', 'Food and Beverages', storeColors,
    categories: ['Food', 'Beverages'],
    sectionCategories: {'Premium': 'Beverages', 'Rice Meals': 'Food',
                        'Sinkers': 'Beverages', 'Food extras': 'Food'},
    addons: [Addon('Sinkers', 'Pearls', 10), Addon('Food extras', 'Egg', 15)]);
const unli = Store('UnliChix', 'Food', storeColors, categories: ['Food'],
    addons: [Addon('Wings Barkada', 'Additional bilao', 70), Addon('', 'Gravy', 10)]);
// const storeColors = [Color(0xFF3F74CC), Color(0xFF1D4FA3)];
// product({section}) builds a Product with id 'p', name 'P', price 50 and that section.

test('drinks get drink add-ons, food gets food add-ons', () {
  expect(addonsFor(drip, product(section: 'Premium'), {}).map((a) => a.name), ['Pearls']);
  expect(addonsFor(drip, product(section: 'Rice Meals'), {}).map((a) => a.name), ['Egg']);
});
test('a group named like a section shows only on that section', () {
  final sections = {'Wings Barkada', 'Silog'};
  expect(addonsFor(unli, product(section: 'Wings Barkada'), sections).map((a) => a.name),
      ['Additional bilao']);
  expect(addonsFor(unli, product(section: 'Silog'), sections), isEmpty);
});
test('unfiled groups stay off food', () {
  expect(addonsFor(unli, product(section: 'Silog'), {'Silog'}), isEmpty); // Gravy is unfiled
});
test('unfiled groups show on items that are not food', () {
  const cafe = Store('Kape', 'Beverages', storeColors, categories: ['Beverages'],
      addons: [Addon('Toppings', 'Cream', 15)]);
  expect(addonsFor(cafe, product(section: 'Coffee'), {'Coffee'}), hasLength(1));
});
```

- [ ] **Step 2: Run it and see it fail.** Run: `flutter test test/order_fit_test.dart`. Expected: FAIL (no `fit.dart`).
- [ ] **Step 3: Implement `itemKind` and `addonsFor` in `lib/order/fit.dart`.**
- [ ] **Step 4: Run it and see it pass.** Run: `flutter test test/order_fit_test.dart`. Expected: PASS.

---

### Task 3: The order being built: lines, prices, JSON, re-pricing

**Files:**
- Create: `lib/order/order_draft.dart`
- Test: `test/order_draft_test.dart`

**Interfaces:**
- Consumes: Task 1's `ChoiceGroup` and the `Store.addons` list.
- Produces:
  - `class ChosenOption { const ChosenOption(String group, String name, int price); }` with `toJson()` / `fromJson()`. For a size, `price` is the full price; for anything else it's the extra.
  - `class OrderLine`. Fields: `final String id` (a local id, `'${DateTime.now().microsecondsSinceEpoch}'` is enough), `productId`, `name`, `basePrice`, `ChosenOption? size`, `List<ChosenOption> choices`, `List<ChosenOption> addons`, `String note`, `int qty`. Getters: `int get unitPrice => (size?.price ?? basePrice) + sum of choices + sum of addons`, `int get lineTotal`, `String get summary`. Also `copyWith({int? qty})`, `bool sameAs(OrderLine other)` (same product, options and note) and JSON.
  - `summary`: the size name, then each choice as `"<option> <group lowercased>"`, then each add-on name, then the note in curly quotes, joined by `' · '`. Example: `Large · 50% sugar · Pearls · “less ice”`.
  - `class OrderDraft`: `storeId`, `storeName`, `String? orderId`, `List<OrderLine> lines`. Getters `count` (sum of qty) and `total`. `toJson()`, and `static OrderDraft? fromJson(Object? json)`, which returns `null` on anything malformed and never throws.
  - `enum LineState { ok, soldOut, gone, optionsChanged }`
  - `class PricedLine { final OrderLine line; final LineState state; final int unitPrice; final bool priceChanged; int get lineTotal; }`
  - `List<PricedLine> reprice(OrderDraft draft, List<Product> menu, Store store)`:
    - product missing → `gone`
    - `!available` → `soldOut`
    - the chosen size is missing from the live sizes, or a choice is missing from its live group, or an add-on is missing from `store.addons` (matched by group + name) → `optionsChanged`
    - otherwise `ok`, priced from live values
    
    `priceChanged` is true when the live price differs from the saved one.
  - `int pricedTotal(List<PricedLine> lines)`: the sum of `ok` lines only.
  - `bool canCheckOut(List<PricedLine> lines)`: true when at least one line exists and every line is `ok`.

- [ ] **Step 1: Write the failing tests**
  - `unitPrice`: size 98 + choice 0 + add-ons 10 + 15 = 123, and `lineTotal` with qty 2 = 246.
  - A line with no size uses `basePrice`.
  - `summary` equals `'Large · 50% sugar · Pearls · “less ice”'`.
  - JSON round trip keeps everything.
  - `OrderDraft.fromJson('garbage')`, `fromJson({'storeId': 3})` and `fromJson(null)` all return `null`.
  - `reprice`:
    - product gone → `gone`
    - `available: false` → `soldOut`
    - live Large price 105 vs saved 98 → `ok`, `unitPrice` 105, `priceChanged` true
    - "Pearls" add-on removed from the store → `optionsChanged`
    - `pricedTotal` skips non-ok lines
    - `canCheckOut` is false with any non-ok line or with none
- [ ] **Step 2: Run them and see them fail.** Run: `flutter test test/order_draft_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement `lib/order/order_draft.dart`** to the interfaces above.
- [ ] **Step 4: Run them and see them pass.** Run: `flutter test test/order_draft_test.dart`. Expected: PASS.

---

### Task 4: The order is kept on the phone (CartController, CartScope)

**Files:**
- Modify: `pubspec.yaml` (add `shared_preferences`, latest), `lib/main.dart`
- Create: `lib/order/cart.dart`
- Test: `test/cart_test.dart`

**Interfaces:**
- Consumes: `OrderDraft`, `OrderLine` (Task 3), `Store`.
- Produces:
  - `abstract interface class CartStorage { Future<String?> read(); Future<void> write(String? json); }`. Writing `null` removes the saved order.
  - `class NoCartStorage implements CartStorage { const NoCartStorage(); }`: reads null, writes nothing.
  - `class MemoryCartStorage implements CartStorage { String? saved; }`
  - `class PrefsCartStorage implements CartStorage`: the key is `'order_draft_v1'`.
  - `class CartController extends ChangeNotifier`. Constructor: `CartController(CartStorage storage)`. Members:
    - `Future<void> load()`: a bad saved value is treated as no order and removed.
    - `OrderDraft? get draft`, `int get count`, `int get total`
    - `bool hasOrderElsewhere(String storeId)`
    - `void add(Store store, OrderLine line)`: merges into an existing line when `sameAs`, with qty capped at 20. Throws `StateError` when the draft is for another store.
    - `void startNew(Store store, OrderLine line)`
    - `void replace(String lineId, OrderLine line)`
    - `void setQty(String lineId, int qty)`: 0 removes the line, and the qty is capped at 20.
    - `void remove(String lineId)`: removing the last line clears the draft.
    - `void clear()`
    - `String ensureOrderId(String Function() newId)`: keeps an existing id.
    
    Every change saves and notifies.
  - `class CartScope extends StatefulWidget`. Constructor: `CartScope({required CartStorage storage, required Widget child})`. It owns a `CartController` and calls `load()` in `initState`. `static CartController of(BuildContext context)` subscribes to changes; `static CartController read(BuildContext context)` doesn't. Without a scope above, both return a shared `CartController(const NoCartStorage())`, so existing tests keep working.
  - `QuickServeApp` gains `final CartStorage cartStorage` (default `const NoCartStorage()`) and wraps the `MaterialApp` in `CartScope`. `main.dart` passes `PrefsCartStorage()`.

- [ ] **Step 1: Write the failing tests**
  - Add, then a fresh controller on the same `MemoryCartStorage` loads it back with the same lines (this is the "survives closing the app" case).
  - **Review Focus 2:** `MemoryCartStorage()..saved = '{not json'` → `load()` gives `draft == null`, and afterwards `saved == null`.
  - Adding the same product with the same options twice gives one line with qty 2. Adding at qty 15 + 10 caps at 20.
  - `add` for another store throws `StateError`, and `hasOrderElsewhere('other')` is true.
  - `startNew` replaces the draft.
  - `setQty(id, 0)` and `remove` of the last line both leave `draft == null`.
  - `ensureOrderId` returns the same id twice and survives a reload.
- [ ] **Step 2: Run them and see them fail.** Run: `flutter test test/cart_test.dart`. Expected: FAIL.
- [ ] **Step 3: Add the package, implement `lib/order/cart.dart`, and wire up `QuickServeApp` and `main.dart`.** Run: `flutter pub add shared_preferences`.
- [ ] **Step 4: Run all the tests.** Run: `flutter test`. Expected: all PASS, including `widget_test.dart` with `const QuickServeApp()`.

---

### Task 5: Pickup times

**Files:**
- Create: `lib/order/pickup.dart`
- Test: `test/pickup_test.dart`

**Interfaces:**
- Consumes: `Store.hours`, `prepMinutes`, `leadDays` (Task 1).
- Produces:
  - `DateTime manilaWall(DateTime instant)`: a UTC `DateTime` whose fields are Manila's wall clock (`instant.toUtc().add(8 h)`).
  - `DateTime fromManila(DateTime day, int minutes)`: the instant for that Manila date (y/m/d of `day`) at `minutes` after midnight.
  - `class PickupDay { final DateTime day; final List<DateTime> slots; }`. `day` is the Manila wall date at 00:00, and `slots` are instants.
  - `bool asapAvailable(Store store, DateTime now)`: true when hours are set, `leadDays == 0`, and today's hours satisfy `open <= nowMin` and `nowMin + prepMinutes <= close`.
  - `DateTime asapTime(Store store, DateTime now) => now + prepMinutes`
  - `List<PickupDay> pickupDays(Store store, DateTime now)`. Days run over offsets `leadDays … leadDays + 7` from the Manila date of `now`. On each day, slots go from the later of `open + prep` and (today only) `nowMin + prep`, rounded **up** to a multiple of 15, through `close − 30`, every 15 minutes. Days with no slots are left out, and the list is empty when `hours == null`.
  - `String dayLabel(DateTime day, DateTime now)`: "Today", "Tomorrow", else `'Tue 16 Dec'`. `String timeLabel(DateTime instant)`: `'2:30 PM'` in Manila time.

- [ ] **Step 1: Write the failing tests.** Hours for every day are 08:00–21:00, prep is 15, and `now` is given as a UTC instant.
  - At 13:07 Manila (`DateTime.utc(2026,12,15,5,7)`, a Tuesday): today's first slot shows "1:30 PM" and the last "8:30 PM", and `asapAvailable` is true.
  - At 20:50 Manila: `asapAvailable` is false (20:50 + 15 > 21:00), today is left out, and the first day is "Tomorrow" with first slot "8:15 AM".
  - `leadDays: 1` → `asapAvailable` is false, the first day is "Tomorrow", and there are 8 days in all.
  - A store closed on Wednesdays → no Wednesday in the list.
  - `hours == null` → `pickupDays` is empty and `asapAvailable` is false.
  - **Review Focus 1:** with `now = DateTime.utc(2026,12,15,16,30)` (00:30 Wed 16 Dec in Manila), `dayLabel(days.first.day, now) == 'Today'` and `days.first.day.day == 16`.
- [ ] **Step 2: Run them and see them fail.** Run: `flutter test test/pickup_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement `lib/order/pickup.dart`.** Use no time zone package: Manila is always UTC+8.
- [ ] **Step 4: Run them and see them pass.** Run: `flutter test test/pickup_test.dart`. Expected: PASS.

---

### Task 6: Product sheet

**Files:**
- Create: `lib/order/product_sheet.dart`
- Modify: `lib/stores/store_screen.dart`: tapping a product card opens the sheet, and the card's View button opens the same sheet. Remove `_showContents`. The sheet shows a package's dishes using the existing `_Description` (make it public as `MenuDescription`, or move it into the sheet file).
- Test: `test/product_sheet_test.dart`. Update the View test in `test/store_page_test.dart`: View now opens the product sheet, which still shows "What's included" and the dishes.

**Interfaces:**
- Consumes: `addonsFor` (Task 2), `OrderLine` (Task 3), `CartScope` (Task 4), `pesos`.
- Produces: `Future<void> showProductSheet(BuildContext context, {required Store store, required Product product, required Set<String> menuSections, OrderLine? editing})`. `store` is the whole store (`widget.store`, not the category view). The menu sections are the set of `section` values in the loaded menu.

Behaviour, pinned:
- **Layout, top to bottom:**
  - the photo (the existing product picture, up to 200 high)
  - the name and the tags line
  - the description
  - Size (radio rows "Medium ₱89")
  - each choice group: radios when `single`, checkboxes when not, with at most `max` ticked
  - the add-ons grouped under their group name ("Pearls +₱10")
  - "Note to the store", a single line with `maxLength: 120`
  - − qty +, from 1 to 20
  - the button
- **Button:**
  - sold out → a disabled "Sold out"
  - else, while a required group is unpicked → a disabled `"Choose a ${group.toLowerCase()}"`, with Size first
  - else "Add to order · ₱{qty × unit}", or "Update item · ₱…" when `editing`
- **Starting state:** single-choice groups start on their `isDefault` option. When `editing` is given, everything starts from that line.
- **Adding:**
  - When `CartScope.read(context).hasOrderElsewhere(store.id)`, first show an `AlertDialog`:
    - title "Start a new order?"
    - body "You have an order from {draft.storeName}. Starting one from {store.name} removes it."
    - actions "Keep {draft.storeName} order" (closes the dialog; the sheet stays) and "Start new order" (`startNew`)
  - Otherwise `add` (or `replace` when editing). Then close the sheet and show a SnackBar "Added to your order".

- [ ] **Step 1: Write the failing widget tests** (use the `_Shop` repository pattern from `store_page_test.dart`, with a `CartScope` over `MemoryCartStorage`):
  - A latte with sizes Medium 89 / Large 98: the button reads "Choose a size". Tap Large → "Add to order · ₱98". Tap + → "Add to order · ₱196". Tap the button → the cart has 1 line, qty 2, total 196.
  - Drip & Co (Task 2 fixture): the sheet for a Rice Meals item shows "Egg" and not "Pearls".
  - A sold-out product: the button "Sold out" is disabled.
  - A draft from Papa Chef's, then adding at Drip & Co → "Start a new order?". "Keep Papa Chef's order" leaves the cart unchanged; "Start new order" leaves only the Drip & Co line.
  - A Sugar group with default 50% → 50% is selected when the sheet opens.
- [ ] **Step 2: Run them and see them fail.** Run: `flutter test test/product_sheet_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement the sheet and hook it into `store_screen.dart`.**
- [ ] **Step 4: Run the sheet and store page tests.** Run: `flutter test test/product_sheet_test.dart test/store_page_test.dart`. Expected: PASS.

---

### Task 7: "You have an order from this shop": the order bar, card badge, Home card

**Files:**
- Create: `lib/order/order_bar.dart`
- Modify: `lib/stores/store_screen.dart` (the bar), `lib/widgets/store_card.dart` (the badge), `lib/home/home_screen.dart` (the card, as the first item under `PageHeader`)
- Test: `test/order_bar_test.dart`

**Interfaces:**
- Consumes: `CartScope.of` (Task 4).
- Produces:
  - `class OrderBar extends StatelessWidget { const OrderBar({required Store store}); }`. Shows only when `draft?.storeId == store.id`. The text is "{n} item(s) · ₱{total} · View order" ("1 item" or "2 items"). Tapping it pushes `OrderScreen(store: store)` (Task 8).
  - `class OrderBadge extends StatelessWidget { const OrderBadge({required String storeId}); }`: a small pill, "Your order · {count}".
  - `class CurrentOrderCard extends StatelessWidget`. It reads "You have an order from {storeName}" with "{n} items · ₱{total}" below, and an "Open" button that pushes `StoreScreen(store: s)`, where `s` is found by id in `storesInHand(StoreScope.of(context))`. If no store matches, the button is hidden.
  - The store page gets the bar via `Scaffold.bottomNavigationBar` (in a `SafeArea`). The scroll view gains bottom padding while the bar shows, so the last card isn't hidden.

- [ ] **Step 1: Write the failing widget tests**
  - Empty cart → no bar, badge or card.
  - A draft for store `drip-and-co` with 2 lines (qty 1 + 1, ₱186) → the store page shows "2 items · ₱186 · View order", the Drip & Co `StoreCard` shows "Your order · 2", and another store's card doesn't.
  - Home shows "You have an order from Drip & Co".
  - Clearing the cart removes all three.
- [ ] **Step 2: Run them and see them fail.** Run: `flutter test test/order_bar_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement the three widgets and place them.**
- [ ] **Step 4: Run all the tests.** Run: `flutter test`. Expected: PASS.

---

### Task 8: Order screen

**Files:**
- Create: `lib/order/order_screen.dart`
- Test: `test/order_screen_test.dart`

**Interfaces:**
- Consumes:
  - `reprice`, `pricedTotal`, `canCheckOut` (Task 3)
  - `CartScope` (Task 4)
  - `showProductSheet(..., editing: line)` (Task 6)
  - `StoreScope.of(context).watchMenu(store.id)`
- Produces: `class OrderScreen extends StatefulWidget { const OrderScreen({required Store store}); }`. "Checkout" pushes `CheckoutScreen(store: store)` (Task 10). Until Task 10 lands, leave a `// TODO(Task 10)` and a disabled button.

Behaviour, pinned:
- **Layout:** the title "Your order" with the store name under it. Then one card per line: the name, `summary`, the price `pesos(lineTotal)`, and − qty +.
  - Tapping the card opens the sheet in edit mode.
  - A bin `IconButton` (with the tooltip "Remove") removes the line, and so does swiping the card away (`Dismissible`).
- **Line states:**
  - `soldOut` shows "Sold out"
  - `gone` shows "No longer on the menu"
  - `optionsChanged` shows "Options changed, tap to edit"
  
  All three are drawn at 0.62 opacity, like sold-out cards on the store page.
- **Prices:** if any line has `priceChanged`, a one-line note "Prices updated" shows above the total. The total is `pricedTotal`.
- **Fixing the order:** if any line is `soldOut` or `gone`, a "Remove sold-out items" button removes them.
- **Checkout button:** "Checkout · ₱{total}", enabled only when `canCheckOut`.
- **When the order empties:** the screen pops back to the store.
- **While the menu loads:** the lines show at their saved prices, and Checkout is off.

- [ ] **Step 1: Write the failing widget tests**
  - Two lines → both summaries show, and − on a qty-1 line removes it.
  - Tapping a line opens the sheet with "Update item".
  - The live menu marks one product `available: false` → "Sold out" shows, Checkout is disabled, and "Remove sold-out items" leaves the other line and enables Checkout.
  - The live price goes up → "Prices updated" shows and the total uses the live price.
  - Removing the last line pops the screen.
- [ ] **Step 2: Run them and see them fail.** Run: `flutter test test/order_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement the screen.**
- [ ] **Step 4: Run them and see them pass.** Run: `flutter test test/order_screen_test.dart`. Expected: PASS.

---

### Task 9: Sending orders: repository and database rules

**Files:**
- Create: `lib/order/order_repository.dart`, `test/support/fake_orders.dart`
- Modify: `firestore.rules`, `lib/main.dart` (`FirestoreOrderRepository` when Firebase is up), `QuickServeApp` (`final OrderRepository orders`, default `const UnavailableOrderRepository()`, wrapped in `OrderScope`)
- Test: `test/order_repository_test.dart`

**Interfaces:**
- Consumes: `PricedLine`, `OrderDraft` (Task 3).
- Produces:
  - `class OrderException implements Exception { const OrderException(String message); }`
  - `abstract interface class OrderRepository { String newOrderId(); Future<void> place(String id, Map<String, dynamic> data); }`
  - `FirestoreOrderRepository`. `newOrderId()` returns `orders.doc().id`, which works offline. `place()` runs `runTransaction`: `get` the doc; if it exists, return; else `set` `data` plus `createdAt: FieldValue.serverTimestamp()`. The whole call has a 15 s `timeout`. Any `FirebaseException`, `TimeoutException` or socket failure becomes `OrderException('Not sent yet. Your order is saved. Check your connection and try again.')`. Use the same `firestoreDatabaseId` as the store repository. **Never a plain `set`**, which would be queued offline and sent later.
  - `class UnavailableOrderRepository`: const. `newOrderId()` returns a random 20-character id. `place` throws `OrderException("Ordering isn't available right now.")`.
  - `class OrderScope extends InheritedWidget { static OrderRepository of(BuildContext context); }`: falls back to `UnavailableOrderRepository`.
  - `Map<String, dynamic> orderData({required OrderDraft draft, required List<PricedLine> lines, required String uid, required String name, required String phone, required bool asap, required DateTime pickupAt, required bool termsAccepted})`. It builds the spec's document shape exactly, with `status: 'sent'`, `pickup.at` as a `Timestamp`, and live `unitPrice` / `lineTotal` / `total`. `size` is `null` when there is no size.
  - The test fake `FakeOrderRepository`:
    - `placed: Map<String, Map>` records sent orders by id
    - `int calls` counts attempts
    - `failNext: int` makes that many calls throw `OrderException` first
    - `Completer? hold` lets a test keep a call pending

- [ ] **Step 1: Write the failing tests for `orderData`.** Its keys are exactly `uid, storeId, storeName, customer, items, total, pickup, termsAccepted, status`. Item keys are `productId, name, qty, unitPrice, lineTotal, note, size, choices, addons`. `total` is the sum of the live line totals. Also test the fake: two `place` calls with one id store one entry.
- [ ] **Step 2: Run them and see them fail.** Run: `flutter test test/order_repository_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement the repository, scope and fake, and wire them into `main.dart` and `QuickServeApp`.**
- [ ] **Step 4: Add the rules.** In `firestore.rules`:
  - Add the order rules below the `users` block.
  - Add these lines to `validStore`: `(!('prepMinutes' in d) || (d.prepMinutes is int && d.prepMinutes >= 1 && d.prepMinutes <= 240))` and `(!('leadDays' in d) || (d.leadDays is int && d.leadDays >= 0 && d.leadDays <= 30))`.
  - Add `'prepMinutes', 'leadDays'` to `ownerFieldsOnly`.
  - Update the header comment: the rule tests went with `website/`, and the emulator needs Java, which isn't installed.

```
    // Orders. A customer creates their own order as 'sent' and reads only
    // their own. Updates (accept, cancel) and the store's access come with M5/M7.
    function validOrder(d) {
      return d.keys().hasOnly(['uid', 'storeId', 'storeName', 'customer', 'items', 'total',
                               'pickup', 'termsAccepted', 'status', 'createdAt'])
        && d.uid == request.auth.uid
        && d.status == 'sent'
        && d.storeId is string
        && exists(/databases/$(database)/documents/stores/$(d.storeId))
        && d.storeName is string && d.storeName.size() <= 60
        && d.customer is map && d.customer.keys().hasOnly(['name', 'phone'])
        && d.customer.name is string && d.customer.name.size() > 0 && d.customer.name.size() <= 60
        && d.customer.phone is string && d.customer.phone.size() > 0 && d.customer.phone.size() <= 24
        && d.items is list && d.items.size() >= 1 && d.items.size() <= 50
        && d.total is int && d.total >= 0 && d.total <= 1000000
        && d.pickup is map && d.pickup.keys().hasOnly(['asap', 'at'])
        && d.pickup.asap is bool && d.pickup.at is timestamp
        && d.termsAccepted is bool
        && d.createdAt == request.time;
    }

    match /orders/{orderId} {
      // resource == null: the send first checks whether this id was already sent.
      allow get: if signedIn() && (resource == null || resource.data.uid == request.auth.uid);
      allow create: if signedIn() && validOrder(request.resource.data);
    }
```

- [ ] **Step 5: Run the tests and the analyzer.** Run: `flutter test test/order_repository_test.dart` and `flutter analyze`. Expected: PASS, no issues. **Don't deploy the rules yet** (Task 12).

---

### Task 10: Checkout and confirmation

**Files:**
- Create: `lib/order/checkout_screen.dart`
- Modify: `lib/order/order_screen.dart` (enable Checkout)
- Test: `test/checkout_test.dart`

**Interfaces:**
- Consumes:
  - Task 5: `pickupDays`, `asapAvailable`, `asapTime`, `dayLabel`, `timeLabel`
  - Task 3: `reprice`, `canCheckOut`
  - Task 4: `CartScope`, `ensureOrderId`
  - Task 9: `OrderScope`, `orderData`
  - `AccountScope`, `LoginScreen`, and `validateName` / `validateRequiredPhone` from `lib/auth/validators.dart`
- Produces:
  - `class CheckoutScreen extends StatefulWidget { const CheckoutScreen({required Store store, DateTime Function() now = DateTime.now}); }`
  - `class OrderSentScreen extends StatelessWidget`: shows "Order sent to {store}", the pickup ("As soon as possible · about 2:45 PM" or "Tue 16 Dec · 2:30 PM"), the lines and the total, and a "Done" button that pops back to the store page (`popUntil` that route).

Behaviour, pinned:
- **On open:** `ensureOrderId(OrderScope.of(context).newOrderId)`, and re-price from the live menu. If `!canCheckOut`, pop back to the order screen.
- **No pickup hours** (`hours == null` or no days): show "{store} hasn't set its pickup hours yet, so it can't take orders in the app." and disable Place order.
- **Pickup:**
  - radio "As soon as possible" with "about {prepMinutes} min", only when `asapAvailable`
  - radio "Choose a time" with a day dropdown (`dayLabel`) and a time dropdown (`timeLabel`). When ASAP isn't offered, "Choose a time" is selected with the first slot.
  - Recompute the slots with `now()` before sending. If the chosen slot is now in the past, select the next one and show "That time has passed; we picked the next one."
- **Your details:** Name and Phone fields, filled from `AccountScope.userOf` whenever the user changes from null to signed in.
- **Terms:** when `store.note` isn't empty, the note's text, then a checkbox "I've read the store's terms". Place order needs it ticked.
- **Summary and button:** each line's name × qty and its price, the total, then "Place order · ₱{total}".
- **Place order:**
  - If nobody is signed in, push `Scaffold(body: LoginScreen())` and listen to `AccountScope`. When a user appears, `popUntil` back to the checkout route (this also closes Sign up if they went there). Then fill the details and stop; they tap Place order again.
  - Otherwise validate the fields, set `_sending = true` (the button shows a spinner and ignores taps), and call `place(orderId, orderData(...))`.
  - On `OrderException`, show its message in an error box above the button with "Try again". Nothing is cleared.
  - On success, read the draft for the confirmation, `CartScope.read(context).clear()`, and `pushReplacement` `OrderSentScreen`.

- [ ] **Step 1: Write the failing widget tests.** Use `now` = 13:07 Manila on Tue 15 Dec 2026, a store open 08:00–21:00 every day, and `FakeOrderRepository` + `FakeAccountRepository`.
  - The pickup shows "As soon as possible" and "about 15 min".
  - A store with `leadDays: 1` has no "As soon as possible" and the day shows "Tomorrow".
  - Hours null → the hours message shows, and Place order is disabled.
  - Terms: a store with a note → Place order is refused until the box is ticked.
  - Logged out: Place order → the login screen shows. Sign in on the fake → back on checkout with the name filled, and the cart unchanged.
  - **Review Focus 5:** a signed-in user with `phone: ''` → Place order shows the phone message, and `fake.calls == 0`.
  - **Double tap:** with `fake.hold` pending, tapping Place order twice gives `fake.calls == 1`.
  - **Review Focus 4:** `fake.failNext = 1` → "Not sent yet. Your order is saved. Check your connection and try again." shows and the cart still has its lines. Try again → `OrderSentScreen` with "Order sent to Drip & Co". `fake.placed` has one entry, under the id saved in the cart before the first attempt. The cart is now empty.
  - The sent document's `pickup.asap` is true and `total` matches the screen.
- [ ] **Step 2: Run them and see them fail.** Run: `flutter test test/checkout_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement the screens and enable Checkout on the order screen.**
- [ ] **Step 4: Run all the tests and the analyzer.** Run: `flutter test` and `flutter analyze`. Expected: all PASS, no issues.

---

### Task 11: Store manager: sizes, choice groups, hours, prep time, days ahead

**Files:**
- Create: `Products/lib/choices.js`
- Modify: `Products/manage.html`, `Products/app.js`, `Products/styles.css`, `Products/README.md` (new fields)
- Test: `Products/test/choices.test.mjs`

**Interfaces:**
- Produces (pure ES module exports):
  - `sizeGroup(options)`: returns `{name: 'Size', min: 1, max: 1, options}`, or `null` for fewer than 2 options. Throws `Error('Give every size a name and a price.')` on a blank name or a non-whole price.
  - `choiceGroupsOf(item)`: the item's `optionGroups` without Size.
  - `buildChoiceGroup({name, mode, max, options, defaultName})`. `mode` is `'required'` (min 1, max 1), `'optional'` (min 0, max 1) or `'many'` (min 0, max = `max`, clamped to the range 1 to the number of options). Options are `{name, price}`, plus `default: true` on the one named `defaultName` (single modes only). Throws on an empty name, no options, a duplicate option name, or a negative or non-whole price.
  - `withGroups(item, groups)`: the item's Size group (if any) followed by `groups`, at most 8 in all. Throws `Error('A product can have at most 8 option groups.')`.
  - `hoursToMap(rows)`: rows are `{day: 'mon', open: '08:00', close: '21:00', closed: bool}`, and the result is `{mon: {open, close}, …}` without closed days. Throws `Error('Mon: closing must be after opening.')` when close ≤ open.
  - `hoursRows(map)`: the reverse, giving all seven days.
  - `copyGroupsToSection(items, section, groups)`: `[{id, optionGroups}]` for each item in `section`, keeping that item's own Size group.

UI, pinned:
- **Product form:**
  - Replace the Medium/Large fields with a sizes list: rows of name + price, "Add size" and a remove ✕. Fill it from `sizeOptions(item)` so existing sizes survive.
  - Below it, "Choice groups": each group is a card with a name, a mode select ("Customer must pick one" / "Pick one, optional" / "Pick up to __"), option rows (name, extra ₱), and a default radio for the single modes. Plus "Add choice group" and a "Copy these choice groups to every product in {section}" button, which asks for confirmation with the number of products, then writes them with `writeBatch`.
  - The live preview shows the choice group names.
- **Store form:**
  - "Pickup hours": seven rows (Mon–Sun) with a Closed checkbox and two `<input type="time">`, plus a "Copy Monday to every day" button.
  - "Usual prep time (minutes)", a number from 1 to 240, default 15.
  - "Order at least __ days ahead", a number from 0 to 30, default 0.
  - Save `hours` (remove the field when every day is closed), `prepMinutes` and `leadDays`.

- [ ] **Step 1: Write the failing node tests** for each export, with the error strings above.
  - Include: `sizeGroup` keeps UnliChix's five sizes with their prices.
  - Include: `withGroups` on a product with a Size group plus 8 choice groups throws.
- [ ] **Step 2: Run them and see them fail.** Run: `cd Products && node --test "test/*.test.mjs"`. Expected: the new tests FAIL and the existing ones pass.
- [ ] **Step 3: Implement `choices.js`, then the form changes in `manage.html` and `app.js`.**
- [ ] **Step 4: Run the node tests.** Run: `cd Products && node --test "test/*.test.mjs"`. Expected: all PASS.
- [ ] **Step 5: Check in the browser.** Run `node serve.mjs` and open http://localhost:5173/manage.
  - Open a Papa Chef's product with "Solo/Sharing" and save it unchanged; its sizes are the same afterwards.
  - Add a "Sugar" group to one Drip & Co drink, then copy it to its section.
  - Set Mon–Sun hours on one store.
  - Check each new field in Firestore with the SDK (see the [Firestore is a named Enterprise DB] memory: database id `default`).

---

### Task 12: Put it together and check on the phone

**Files:** none new.

- [ ] **Step 1: Run the full checks.** Run: `flutter analyze`, `flutter test`, and `cd Products && node --test "test/*.test.mjs"`. Expected: no issues, everything passes.
- [ ] **Step 2: Ask the user** before running `npx firebase-tools deploy --only firestore`. Once they say yes, deploy.
- [ ] **Step 3: Fill in pickup hours** for the six stores in the store manager, using the hours the user gives. Ask for them: they aren't in the data.
- [ ] **Step 4: Run it on the phone** (`flutter run --profile`). At Drip & Co:
  - add a Large latte with Pearls, then a rice meal with Egg
  - close the app and reopen it; the Home card and store badge are still there
  - check out ASAP, logging in at Place order
  - turn on airplane mode, Place order, and see the "Not sent yet" message
  - turn airplane mode off, Try again, and see "Order sent"
  - confirm one `orders/{id}` exists with the right total
- [ ] **Step 5: Tick M1, M2 and M3** in `docs/2026-12-13-app-review.md`.
