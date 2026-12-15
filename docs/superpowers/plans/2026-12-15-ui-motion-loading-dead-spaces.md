# Motion, Loading Screens and Dead Spaces Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give every wait in the app and on the store-owner website a designed loading state, fill the big empty areas with drawings in the style of the "No stores yet" storefront, and add quick motion that always comes to rest, without changing how anything works.

**Architecture:** App: four small motion widgets (`micro_motion.dart`), painted placeholder "bones" (`skeleton.dart`, with the shapes in `placeholders.dart`), the plate loader taken out of `LoadingScreen`, and three new `CustomPainter` drawings that play once and rest. Screens only change what they show while loading or empty. Website: CSS plus SVG files in `img/art/`, drawn in the same design coordinates as the app's painters and attached through the class names the scripts already emit. A dev-only screenshot tool lets each website task be checked by eye.

**Tech Stack:** Flutter 3.50.1 (`package:material_ui`, Nunito, `Brand`, `BrandMotion`), `flutter_test`. Plain HTML/CSS/SVG, `node --test` (Node 26), Edge or Chrome driven over the DevTools protocol for screenshots. No new packages.

**Spec:** `docs/superpowers/specs/2026-12-15-ui-motion-loading-dead-spaces-design.md`

## Before you start

- The user's uncommitted work on `store-owner-website` touches files this plan changes (`home_screen.dart`, `store_screen.dart`, `order_parts.dart`, `pay_card.dart`, `menu_switches.dart`, `store_order_screen.dart`, `Products/README.md` and others). Wait until the user has committed it, and never commit it yourself. `git status --short` must list nothing except this plan and the spec.
- Then `git switch -c ui-polish`, and commit the spec and this plan once the user agrees.
- Baseline: `flutter test` → `All tests passed!`; in `Products/`: `node --test "test/*.test.mjs"` → `# fail 0`.

## Global Constraints

- **No behaviour changes.** Not one `.js` file changes. This guard must print nothing before every commit: `git diff --stat store-owner-website...HEAD -- Products/js lib/order/cart.dart lib/order/order_draft.dart lib/order/order_record.dart lib/order/order_repository.dart lib/order/pickup.dart lib/order/live_store.dart lib/order/fit.dart lib/account lib/auth lib/device lib/common lib/main.dart lib/firebase_options.dart lib/stores/store_data.dart lib/stores/product_data.dart lib/stores/search.dart lib/stores/open_status.dart lib/store_side/owner_repository.dart firestore.rules firestore.indexes.json pubspec.yaml`. In `lib/stores/store_repository.dart` only `StoresBuilder` changes. In `orders_board.dart`, `_onOrders` and `_seen` stay exactly as they are.
- **Same words.** Every message, label and button text stays exactly as it is, and new pictures add no words. Placeholders and drawings sit in `ExcludeSemantics` and `IgnorePointer`. On the web, art is CSS backgrounds or `<img alt="">`.
- **Only one existing test expectation changes:** `test/stores_test.dart:263` expects `StoresPageSkeleton` instead of `CircularProgressIndicator`.
- **Colours** come only from `Brand` in the app. SVGs use only: navy `#052965`, royal `#1D4FA3`, sky `#8DB3EE`, skyLight `#D6E5FC`, paperDeep `#E3ECFB`, mist `#C6D6F2`, bun `#E99A4F`, white `#FFFFFF`. Drawings follow `StorefrontPainter` (`lib/widgets/storefront_art.dart`): navy outlines, white fronts, royal and white awnings, sky tints, one bun accent, logo sparkles (`sparklePath`/`paintSparkle` in `brand_shapes.dart`). No emoji, no invented data.
- **Motion speeds** (`BrandMotion`, Task 1): things tapped all the time take 110–180 ms with no bounce; occasional changes take 220–320 ms with at most a small overshoot; rare moments take up to 1.6 s, then rest.
- **Reduce motion** (`MediaQuery.disableAnimationsOf`): every new animation shows its final frame, and nothing keeps running. On the web, the global `prefers-reduced-motion` block in `styles.css` covers all new CSS. Only the opening plate's rim keeps turning, at one turn per 9.6 s.
- **Motion always stops.** Drawings play once and rest. Loading loops run only while loading, and stop after `BrandMotion.loadingCap` (20 s), resting on a still frame while the words stay. (My call: it saves the store phone's battery, and it stops `pumpAndSettle` from hanging when a test never answers.) No `Timer`s; use `AnimationController`s.
- **Phone cost** (Honor, weak Adreno GPU, 60 Hz):
  - No `Opacity` or `FadeTransition` over anything bigger than a card.
  - No `BackdropFilter`, `ShaderMask` or `saveLayer`.
  - Anything that repaints every frame sits in a `RepaintBoundary`.
  - Gradients only inside bones.
- **Website rules:**
  - SVGs live in `Products/img/art/`. Each has a `viewBox`, no `<script>`, no `on…=` attributes, no `http` links, and is under 30 KB. `test/art.test.mjs` (Task 8) checks this.
  - Board content stays still, because the board redraws every 60 s.
  - Rules only for `/store` go in `css/store.css` (only `store.html` loads it). Shared rules go in `css/styles.css`.
  - `/manage` gets only the opening plate and the sign-in panel.
- **Checks for every task:**
  - `flutter analyze` → `No issues found!`
  - The task's own tests pass.
  - Before app commits: `flutter test` → `All tests passed!`
  - Before website commits: `node --test "test/*.test.mjs"` in `Products/` → `# fail 0`.
- **Commits:** use explicit paths only: `git add -- <paths>`, then `git commit -m "<subject>" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" -- <paths>`. Subjects start with `App:` or `Website:` and use plain words.

## Review Focus

1. **Data that arrives quickly (under 150 ms)** never flashes a placeholder or the plate. Both stay invisible for `BrandMotion.placeholderDelay`. Tests: Task 2 "bones stay hidden…", Task 3 "WaitingState…", Task 4 "a quick answer never shows a placeholder".
2. **Large text (scale 2.0)** on the placeholders, the Home street, the empty Orders page and the empty board: nothing overflows. Tests: Tasks 4, 10, 11 and 12, each "large text…".
3. **A small phone (360×640) on Home as a guest, with the nudge card:** the street comes after all the content and scrolls with it, never covering the card. Test: Task 10 "small phone…".
4. **An order's status changes while the tracking screen is open:** the pulse starts again once on the new step, "Ready for pickup" bursts once, Picked up shows no pulse, and the headline ends on today's words. Tests: Task 18.
5. **Rebuilds and returning to a tab** (the cart changing, switching tabs, the board's search) never replay a drawing or a glow. Tests: Task 1 "PlayOnce…", Task 10 "switching tabs…", Task 19 "a rebuild…".

---

### Task 1: Motion numbers and the small motion pieces

**Files:**
- Modify: `lib/theme/transitions.dart` (new constants in `BrandMotion`)
- Create: `lib/widgets/micro_motion.dart`
- Modify: `test/support/test_app.dart` (add `reduceMotion`)
- Test: `test/micro_motion_test.dart`

**Interfaces:**
- Produces:
  - In `BrandMotion`, as `Duration`s: `press` 110 ms, `release` 180 ms, `bump` 260 ms, `settle` 320 ms, `scene` 1600 ms, `placeholderDelay` 150 ms, `shimmer` 1300 ms, `loadingCap` 20 s, `pulse` 1200 ms, `glow` 1200 ms. Also `static const pulses = 3` and `static const pressScale = 0.97`.
  - `PressScale({Key? key, required Widget child})`: the child shrinks to `pressScale` while a finger is down. It never takes part in the tap itself.
  - `BumpOnChange({Key? key, required Object? value, required Widget child})`: one hop (1 → 1.18 → 1 over `bump`) each time `value` changes, and nothing on the first build.
  - `PlayOnce({Key? key, required Duration duration, required Widget Function(BuildContext context, double t) builder})`:
    - `t` runs from 0 to 1 in a straight line, once.
    - It starts when the page it's on has finished arriving.
    - It never replays while its state lives.
    - With reduce motion, `t == 1` from the first build.
  - `testApp({…, bool reduceMotion = false})`: when true, `MaterialApp.builder` wraps the app in `MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!)`.

- [ ] **Step 1: Write the failing tests** in `test/micro_motion_test.dart`:

```dart
double scaleOf(WidgetTester t) => t.widget<AnimatedScale>(find.descendant(
    of: find.byType(PressScale), matching: find.byType(AnimatedScale))).scale;

testWidgets('PressScale shrinks while held and the tap still works', (tester) async {
  var taps = 0;
  await tester.pumpWidget(testApp(home: Center(child: PressScale(
      child: FilledButton(onPressed: () => taps++, child: const Text('Go'))))));
  final finger = await tester.startGesture(tester.getCenter(find.text('Go')));
  await tester.pump(BrandMotion.press);
  expect(scaleOf(tester), BrandMotion.pressScale);
  await finger.up();
  await tester.pumpAndSettle();
  expect(scaleOf(tester), 1.0);
  expect(taps, 1);
});
```

  Further tests:
  - `'PressScale lets go when the finger moves to scroll'`: start a gesture, `moveBy(const Offset(0, 30))`, `pump()` → `scaleOf == 1.0`.
  - `'PressScale stays still with reduce motion'`: `testApp(reduceMotion: true)`, start a gesture, `pump()` → `scaleOf == 1.0`.
  - `'BumpOnChange hops only when the value changes'`: use a `StatefulBuilder` that holds `value`.
    - First `pump()` → `tester.hasRunningAnimations` is false.
    - Change the value, `pump()` → true. `pumpAndSettle()` → false.
    - Rebuild with the same value, `pump()` → false.
  - `'BumpOnChange does nothing with reduce motion'`: change the value, `pump()` → `hasRunningAnimations` is false.
  - `'PlayOnce waits for its page, plays once, then rests'`:
    - A button pushes a `MaterialPageRoute` whose page is a `ValueListenableBuilder<int>` (a notifier the test controls) around `PlayOnce(duration: BrandMotion.scene, builder: (_, t) { seen.add(t); return const SizedBox(); })`.
    - Tap the button, `pump()`, then `pump(BrandMotion.page ~/ 2)` → `seen.last == 0`.
    - `pumpAndSettle()` → `seen.last == 1.0`.
    - `seen.clear()`, bump the notifier, `pump(BrandMotion.scene)` → `seen` is not empty and every value is `1.0`.
  - `'PlayOnce shows the end at once with reduce motion'`: same page under `testApp(reduceMotion: true)` → the first value recorded is `1.0`, and after the push settles, `seen.every((t) => t == 1.0)`.

- [ ] **Step 2: Run to see them fail.** `flutter test test/micro_motion_test.dart` → compile error: `PressScale` isn't defined.
- [ ] **Step 3: Implement**, in `lib/widgets/micro_motion.dart`:
  - `PressScale`: a `Listener` (not a gesture detector) around `AnimatedScale(duration: pressed ? press : release, curve: Curves.easeOut)`. It lets go on pointer up, on cancel, or when the finger moves more than `kTouchSlop` from where it went down.
  - `BumpOnChange`: one controller over `bump`, driving a `ScaleTransition` with a `TweenSequence`: 1→1.18 for 40 % of the time (easeOut), then 1.18→1 for 60 % (easeIn).
  - `PlayOnce`: decide in `didChangeDependencies` while not yet started:
    - With reduce motion, set the value to 1.
    - Else, if `ModalRoute.of(context)?.animation` exists and isn't complete, start once its status becomes completed (remove that listener in `dispose`).
    - Otherwise start now.
- [ ] **Step 4: Run to see them pass.** `flutter test test/micro_motion_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: motion numbers and small press, hop and play-once pieces`: `lib/theme/transitions.dart lib/widgets/micro_motion.dart test/support/test_app.dart test/micro_motion_test.dart`

### Task 2: Placeholder bones

**Files:**
- Create: `lib/widgets/skeleton.dart`
- Test: `test/skeleton_test.dart`

**Interfaces:**
- Consumes: `BrandMotion.placeholderDelay`, `shimmer` and `loadingCap` (Task 1).
- Produces:
  - `Shimmer({Key? key, required Widget child})`, with a public `ShimmerState`:
    - `bool get showing`: false during the first `placeholderDelay`.
    - `double? get band`: where the light is across each bone, from 0 to 1. It is null before the delay, after `loadingCap`, and with reduce motion.
    - One controller serves every bone below it. It wraps its child in `RepaintBoundary` and `ExcludeSemantics`.
  - `Bone({Key? key, double? width, required double height, double radius = 8})`:
    - A `Brand.paperDeep` rounded rectangle; a null width means as wide as allowed.
    - Under a showing `Shimmer`, a `Brand.paperLight` band at alpha 0.7, 40 % of the bone's width, sweeps from left to right.
    - It is invisible while its `Shimmer` isn't showing yet, and still and visible outside any `Shimmer`.
    - It repaints through `CustomPainter(repaint:)` and never rebuilds.

- [ ] **Step 1: Write the failing tests** in `test/skeleton_test.dart`:

```dart
ShimmerState shimmer(WidgetTester t) => t.state<ShimmerState>(find.byType(Shimmer));
Widget bones({bool reduce = false}) => testApp(reduceMotion: reduce,
    home: const Shimmer(child: Column(children: [Bone(width: 120, height: 16), Bone(height: 12)])));

testWidgets('bones stay hidden for the first 150 ms, then show with a moving light', (tester) async {
  await tester.pumpWidget(bones());
  await tester.pump(const Duration(milliseconds: 100));
  expect(shimmer(tester).showing, isFalse);
  await tester.pump(const Duration(milliseconds: 100));
  expect(shimmer(tester).showing, isTrue);
  final before = shimmer(tester).band;
  await tester.pump(const Duration(milliseconds: 300));
  expect(shimmer(tester).band, isNot(before));
});

testWidgets('the light stops after the loading cap and the bones stay', (tester) async {
  await tester.pumpWidget(bones());
  await tester.pump(BrandMotion.loadingCap + const Duration(milliseconds: 100));
  expect(tester.hasRunningAnimations, isFalse);
  expect(shimmer(tester).showing, isTrue);
  expect(shimmer(tester).band, isNull);
});
```

  Further tests:
  - `'taking the placeholder away stops its animation'`: `pump(300 ms)`, then `pumpWidget(testApp(home: const SizedBox()))` → `hasRunningAnimations` is false.
  - `'reduce motion: still bones, nothing running after the delay'`: `bones(reduce: true)`, `pump(200 ms)` → `showing` is true, `band` is null, `hasRunningAnimations` is false.
  - `'screen readers hear nothing from a placeholder'`: with `tester.ensureSemantics()`, `Shimmer(child: Text('hidden words'))` → `find.bySemanticsLabel('hidden words')` finds nothing.

- [ ] **Step 2: Run to see them fail.** `flutter test test/skeleton_test.dart` → `Shimmer` isn't defined.
- [ ] **Step 3: Implement.**
  - One controller runs over `loadingCap`; with reduce motion it runs over `placeholderDelay` only.
  - `elapsed = value × loadingCap`.
  - `band = ((elapsed − placeholderDelay) % shimmer) / shimmer`, but only while showing and before the controller finishes.
  - Share the controller with the bones through a private `InheritedWidget`.
- [ ] **Step 4: Run to see them pass.** `flutter test test/skeleton_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: placeholder bones with a soft light that sweeps, then rests`: `lib/widgets/skeleton.dart test/skeleton_test.dart`

### Task 3: The plate loader as its own piece

**Files:**
- Create: `lib/widgets/plate_loader.dart`
- Modify: `lib/loading/loading_screen.dart` (`_Plate` and `_PlatePainter` move out; `LoadingScreen` shows `PlateLoader()` where `_Plate` was)
- Test: `test/plate_loader_test.dart` (`test/widget_test.dart` must stay green)

**Interfaces:**
- Consumes: `BrandMotion.placeholderDelay` and `loadingCap`.
- Produces:
  - `PlateLoader({Key? key, double size = 188, Duration delay = Duration.zero})`, with a public `PlateLoaderState` (`bool get showing`):
    - It keeps today's `_Plate` look at any size, with every measure scaled by `size / 188`: a white plate, a mist ring, a 14-dash royal rim that turns once every four 2400 ms loops, the Q mark (116/188 of the size) with today's dash motion, and the three sparkles.
    - It is invisible for `delay`.
    - It loops until `loadingCap`, then rests in its still pose. With reduce motion it shows the still pose after `delay`.
    - It sits in a `RepaintBoundary` and `ExcludeSemantics`.
  - `WaitingState({Key? key, required String text, double plate = 120})`:
    - Centred, and scrolls when space is short.
    - Shows `PlateLoader(size: plate, delay: BrandMotion.placeholderDelay)`, a 16 px gap, then `Text(text, textAlign: TextAlign.center, style: Brand.text(16, weight: 700, color: Brand.slate))`.
    - The words show at once.

- [ ] **Step 1: Write the failing tests** in `test/plate_loader_test.dart`:
  - `'the plate turns while loading, then rests after the cap'`: `pump(100 ms)` → `hasRunningAnimations` is true. `pump(BrandMotion.loadingCap)` → false.
  - `'WaitingState: the words at once, the plate after 150 ms'`:
    - On the first frame, `find.text('Loading your order…')` finds one widget, and `tester.state<PlateLoaderState>(find.byType(PlateLoader)).showing` is false.
    - After `pump(200 ms)`, `showing` is true.
  - `'reduce motion: a still plate'`: `pump(200 ms)` → `showing` is true and `hasRunningAnimations` is false.
  - `'WaitingState fits a 100 px tall space'`: `SizedBox(height: 100, child: WaitingState(text: 'Loading your order…'))` → `tester.takeException()` is null.
- [ ] **Step 2: Run to see them fail.** `flutter test test/plate_loader_test.dart` → `PlateLoader` isn't defined.
- [ ] **Step 3: Implement** (the move plus the delay and the cap).
- [ ] **Step 4: Run to see them pass.** `flutter test test/plate_loader_test.dart test/widget_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: the plate loader becomes a piece any wait can use`: `lib/widgets/plate_loader.dart lib/loading/loading_screen.dart test/plate_loader_test.dart`

### Task 4: Placeholders for the store lists and the menu

**Files:**
- Create: `lib/widgets/placeholders.dart`
- Modify:
  - `lib/widgets/store_card.dart`
  - `lib/widgets/page_parts.dart` (`PageHeader`)
  - `lib/stores/store_repository.dart` (`StoresBuilder` only)
  - `lib/stores/stores_screen.dart`
  - `lib/home/home_screen.dart`
  - `lib/stores/store_screen.dart` (the menu's loading branch)
  - `test/support/fake_stores.dart`
  - `test/stores_test.dart:263`
- Test: `test/placeholders_test.dart`

**Interfaces:**
- Consumes: `Shimmer` and `Bone` (Task 2).
- Produces:
  - `StoreCard.rowHeight(BuildContext context) → double`: `140 + MediaQuery.textScalerOf(context).scale(92)`, moved from `home_screen.dart`.
  - `StoreCard.gridExtent(BuildContext context) → double`: `118 + …scale(92)`.
  - `SliverGridDelegate storeGridDelegate(BuildContext context)` in `store_card.dart`: today's Stores grid (max cross-axis extent 220, spacing 14, `mainAxisExtent: StoreCard.gridExtent(context)`). Home and Stores use these three instead of their own numbers.
  - `StoresBuilder({…, Widget? placeholder})`: shown through today's `_state` instead of the spinner while the first list loads. The spinner stays as the fallback.
  - `PageHeader({…, Widget? subtitleChild})`: shown in place of the subtitle text when given.
  - In `placeholders.dart`, each wrapped in its own `Shimmer`:
    - `StoreCardSkeleton()`: a `StoreCard`'s outline (a tile bone, a name bone, a line bone), with the same card shape and padding.
    - `StoreRowSkeleton()`: Home's row. `SizedBox(height: StoreCard.rowHeight(context))`, cards 164 wide and 12 apart, 20 px side padding, not scrollable.
    - `StoresPageSkeleton()`: `PageFrame` plus `PageHeader(title: 'Stores', subtitle: '', subtitleChild: const Bone(width: 150, height: 14))` plus six `StoreCardSkeleton`s laid out with `storeGridDelegate`.
    - `MenuSkeleton({Key? key, int rows = 4})`: rows shaped like `_ProductTile` (a 78×78 picture bone with radius 18, then name, description and price bones), with the menu list's padding.
  - `HeldStoreRepository implements StoreRepository` in `test/support/fake_stores.dart`:
    - `final stores = StreamController<List<Store>>.broadcast()` and `final menu = StreamController<List<Product>>.broadcast()`.
    - `watchStores()` and `watchMenu()` return their streams, and `image()` returns null.
    - Nothing arrives until the test adds it.

- [ ] **Step 1: Write the failing tests** in `test/placeholders_test.dart` (close the held controllers with `addTearDown`):
  - `'Stores tab while loading: its header and placeholder cards, no spinner'`:
    - `testApp(stores: held, home: const StoresScreen())`, `pump()`.
    - `find.text('Stores')` finds one widget, `StoreCardSkeleton` finds widgets, and `CircularProgressIndicator` finds nothing.
    - `held.stores.add([sampleStore()])`, then `pumpAndSettle()` → one `StoreCard`, and no `StoreCardSkeleton`.
  - `'Home while loading: a placeholder row exactly as tall as the real one'`: `testApp(stores: held, home: const HomeScreen())`, `pump()` → `tester.getSize(find.byType(StoreRowSkeleton)).height == StoreCard.rowHeight(tester.element(find.byType(StoreRowSkeleton)))`.
  - `'store page while the menu loads: placeholder rows, no spinner'`: `testApp(stores: held, home: StoreScreen(store: sampleStore()))`, `pump()` → one `MenuSkeleton`, no `CircularProgressIndicator`.
  - `'a quick answer never shows a placeholder'`:
    - On the Stores tab, `pump(100 ms)` → `tester.state<ShimmerState>(find.byType(Shimmer).first).showing` is false.
    - Add the stores and `pump()` → `find.byType(Shimmer)` finds nothing.
  - `'large text (2.0): the three placeholders fit'`:
    - Set `tester.platformDispatcher.textScaleFactorTestValue = 2.0`, with `addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue)`.
    - For each of the three screens, `pump(200 ms)` → `tester.takeException()` is null.
  - In `test/stores_test.dart:263`: `expect(find.byType(StoresPageSkeleton), findsOneWidget);`, plus its import.
- [ ] **Step 2: Run to see them fail.** `flutter test test/placeholders_test.dart` → `StoreCardSkeleton` isn't defined.
- [ ] **Step 3: Implement.**
  - `StoresScreen` passes `placeholder: const StoresPageSkeleton()`.
  - Home's `StoresBuilder` passes `placeholder: const StoreRowSkeleton()`.
  - The store page's menu-loading branch shows `const MenuSkeleton()` where the spinner was.
- [ ] **Step 4: Run to see them pass.** `flutter test test/placeholders_test.dart test/stores_test.dart test/store_page_test.dart test/home_orders_test.dart test/order_bar_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: store lists and menus show placeholder cards while loading`: the nine paths above plus `test/placeholders_test.dart`.

### Task 5: Customer waits: the orders list, one order, the QR

**Files:**
- Modify:
  - `lib/widgets/placeholders.dart`
  - `lib/orders/orders_tab.dart` (the loading branch)
  - `lib/orders/order_track_screen.dart` (`_Waiting`)
  - `lib/orders/pay_card.dart` (the QR box while loading)
- Test: `test/customer_waits_test.dart`

**Interfaces:**
- Consumes: `Shimmer`, `Bone`, `WaitingState` and `PlateLoader`.
- Produces:
  - `OrderRowsSkeleton({Key? key, int rows = 3})`:
    - The Orders list's `SoftCard` (padding zero, 20 px side margins, as in `_Rows`).
    - Rows shaped like `OrderRow`: minimum height 64, padding 16/12/8/12, a title bone, a detail bone, and a 64×24 status-chip bone (radius 12) on the right.
    - Dividers indented 16.
  - `QrSkeleton({Key? key, double size = 196})`: three square "finder" bones in the corners and a few small bones, `size` square.
- Changes on screen:
  - Orders tab while loading: `_Page(children: [_Line('Loading your orders…'), OrderRowsSkeleton()])`.
  - `_Waiting` becomes `WaitingState(text: 'Loading your order…')`. Update its doc comment.
  - Pay card while the QR loads: the 220×220 box shows `QrSkeleton(size: 220)`, with today's 'Loading QR…' text centred over it on a white pill (14/700 slate). The failure text and its 72 px height stay as they are.

- [ ] **Step 1: Write the failing tests** in `test/customer_waits_test.dart` (set up as in `test/orders_tab_test.dart` and `test/order_track_test.dart`):
  - `'Orders tab while loading: the same line over placeholder rows'`:
    - On the first frame, `find.text('Loading your orders…')` and `OrderRowsSkeleton` each find one widget.
    - After `pumpAndSettle()`, `OrderRowsSkeleton` finds nothing.
  - `'order tracking while loading: the plate and the same line'`: on the first frame, `PlateLoader` and `find.text('Loading your order…')` each find one widget.
  - `'pay card while the QR loads: a QR-shaped placeholder and the same words'`:
    - `pump()` until 'Loading QR…' shows (once or twice) → one `QrSkeleton`.
    - After `pumpAndSettle()`, the QR `Image` shows and `QrSkeleton` finds nothing.
- [ ] **Step 2: Run to see them fail.** `flutter test test/customer_waits_test.dart` → `OrderRowsSkeleton` isn't defined.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run to see them pass.** `flutter test test/customer_waits_test.dart test/orders_tab_test.dart test/order_track_test.dart test/checkout_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: order screens show placeholders and the plate while loading`: the five paths.

### Task 6: Store-side waits

**Files:**
- Modify:
  - `lib/store_side/side_parts.dart`
  - `lib/widgets/placeholders.dart`
  - `lib/store_side/orders_board.dart` (the loading branch only)
  - `lib/store_side/menu_switches.dart` (the loading branch)
  - `lib/store_side/store_order_screen.dart` ('Loading the order…')
  - `lib/store_side/store_settings.dart` ('Loading your store…', and the QR box while loading)
- Test: `test/side_waits_test.dart`

**Interfaces:**
- Consumes: `OrderRowsSkeleton` and `QrSkeleton` (Task 5), and `WaitingState` (Task 3).
- Produces:
  - `SideLoading({Key? key, required String text, required Widget placeholder})`: a top-aligned `ListView` (bottom padding 32) showing `SideNote(text)`, a 12 px gap, then `placeholder`.
  - `SwitchRowsSkeleton({Key? key, int rows = 6})`: a `SoftCard` (20 px side margins) of rows. Each row has a name bone (160×16) and, on the right, a switch-shaped bone (52×32, radius 16), with dividers between.
- Changes on screen:
  - Board: `SideLoading(text: 'Loading orders…', placeholder: OrderRowsSkeleton())`.
  - Menu: `SideLoading(text: 'Loading the menu…', placeholder: SwitchRowsSkeleton())`.
  - One order: `WaitingState(text: 'Loading the order…')`.
  - Settings while `!_loaded`: `WaitingState(text: 'Loading your store…')`. The "isn't in QuickServe" `SideNote` stays.
  - Settings QR box while loading: `_QrBox(child: Stack(alignment: Alignment.center, children: [QrSkeleton(size: _qrSide - 24), const Text('Loading QR…')]))`.
  - 'Loading the receipt…' stays a plain line, because it sits inside the order's details.

- [ ] **Step 1: Write the failing tests** in `test/side_waits_test.dart` (set up as in `test/orders_board_test.dart` and `test/store_settings_test.dart`). Check the first frame of each:
  - `OrdersBoard`: 'Loading orders…' and `OrderRowsSkeleton`.
  - `MenuSwitches`: 'Loading the menu…' and `SwitchRowsSkeleton`.
  - `StoreOrderScreen(orderId: 'o1')`: `PlateLoader` and 'Loading the order…'.
  - `StoreSettings`: `PlateLoader` and 'Loading your store…'.
  - Then `pumpAndSettle()` → the placeholders are gone.
- [ ] **Step 2: Run to see them fail.** `flutter test test/side_waits_test.dart` → `SideLoading` isn't defined.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run to see them pass.** `flutter test test/side_waits_test.dart test/orders_board_test.dart test/store_settings_test.dart test/store_side_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: the store side shows placeholders and the plate while loading`: the seven paths.

### Task 7: A screenshot tool for the website

**Files:**
- Create: `Products/tools/shots.mjs` (dev only; hosting already leaves out `tools/**`)

**Interfaces:**
- Produces: `node tools/shots.mjs [--reduce] [--only <name>]`, run in `Products/`. It:
  - Starts `tools/serve.mjs` with `PORT=5198`.
  - Opens a headless browser: the `BROWSER` env var, else `C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe`, else `C:\Program Files\Google\Chrome\Application\chrome.exe`. It uses `--remote-debugging-port=9333` and a fresh temporary profile.
  - Drives the browser over the DevTools protocol with Node's built-in `WebSocket` (no packages).
  - Waits 1.2 s after each page settles, so entrance motion has finished.
  - Writes `../build/web-shots/<name>[-reduce].png` and prints `wrote <path>` for each.
  - Closes the browser and the server, and exits 0.
  - With `--reduce`, it emulates `prefers-reduced-motion: reduce`.
- Scenes (17):
  - `landing-1440` (1440×900) and `landing-390` (390×844): `/`, full page. Scroll to the bottom in 400 px steps 100 ms apart, then back to the top, so the parts that rise in on scroll are showing.
  - `signup-1440`, `signup-1024`, `signup-390`: `/signup.html`.
  - `store-boot-1440` and `manage-boot-1440`: `/store.html` and `/manage.html`, with `*gstatic.com*` blocked (`Network.setBlockedURLs`) so they stay on the opening screen.
  - `store-login-1440`, `store-login-1024`, `store-login-390`, `manage-login-1440`: wait (up to 15 s) for `document.body.dataset.view === 'login'`.
  - `store-board-loading-1440`, `store-board-empty-1440`, `store-board-search-1440`, `store-board-busy-1440`, `store-board-empty-390`, `store-menu-loading-1440`:
    - Wait until `data-view` leaves `boot`. Hide every `main .view`, show `#view-store`, and set `data-view="store"`.
    - Fill `#panel-orders` (or `#panel-menu`, with that tab shown) with markup that copies the elements and classes `js/store/board.js` and `js/store/menu.js` emit for:
      - loading: `p.owner-note`
      - no orders: `div.empty.board__empty > p.empty__text`, with the search empty
      - no match: the same, with `ZZZ` typed in `.search__input`
      - busy: all five columns, a few `.order-card`s, and at least one column showing `p.board__none`

- [ ] **Step 1: Write `tools/shots.mjs`.**
- [ ] **Step 2: Check it.** `node tools/shots.mjs --only store-boot-1440` → `wrote ../build/web-shots/store-boot-1440.png`. Open the PNG: today's small ring and "Loading…".
- [ ] **Step 3: Take the "before" set.** `node tools/shots.mjs` → 17 `wrote` lines. Copy them into `../build/web-shots/before/`. `store-board-busy-1440.png` shows five columns.
- [ ] **Step 4: Commit** `Website: a screenshot tool for checking pages by eye`: `Products/tools/shots.mjs`

### Task 8: The website's art check and the opening plate

**Files:**
- Create: `Products/test/art.test.mjs`, `Products/img/art/plate-rim.svg`, `Products/img/art/plate-sparkles.svg`
- Modify:
  - `Products/test/hosting.test.mjs` (one more test)
  - `Products/css/styles.css` (`.boot__mark` and its parts, two keyframes, the reduced-motion block)

**Interfaces:**
- Produces: `test/art.test.mjs`, which every later website task relies on, and the 132 px plate on the `/store` and `/manage` opening screens.

- [ ] **Step 1: Write the tests.** `test/art.test.mjs`:

```js
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, existsSync, statSync } from 'node:fs';

const svgs = existsSync('img/art') ? readdirSync('img/art').filter((f) => f.endsWith('.svg')) : [];

test('every picture in img/art is a small, safe SVG', () => {
  for (const f of svgs) {
    const text = readFileSync(`img/art/${f}`, 'utf8');
    assert.match(text, /viewBox="/, f);
    assert.doesNotMatch(text, /<script/i, f);
    assert.doesNotMatch(text, /\son[a-z]+\s*=/i, f);
    assert.doesNotMatch(text, /href="(https?:)?\/\//i, f);
    assert.ok(statSync(`img/art/${f}`).size < 30_000, f);
  }
});

test('every img/art picture the styles and pages use exists', () => {
  const css = readdirSync('css').map((f) => readFileSync(`css/${f}`, 'utf8')).join('\n');
  const html = readdirSync('.').filter((f) => f.endsWith('.html')).map((f) => readFileSync(f, 'utf8')).join('\n');
  const used = [...css.matchAll(/url\(\.\.\/(img\/art\/[^)'"]+)\)/g), ...html.matchAll(/src="(img\/art\/[^"]+)"/g)];
  for (const [, path] of used) assert.ok(existsSync(path), `missing ${path}`);
});
```

  Append to `test/hosting.test.mjs`: `'every picture in img/art is published'`. No file in `img/art/` may match any of the file's existing ignore `PATTERNS`, checked the same way its other tests do.
- [ ] **Step 2: Restyle the opening plate** in `css/styles.css`:
  - `.boot__mark`: 132×132, a white disc with `box-shadow: inset 0 0 0 6px #C6D6F2` (the mist ring) and today's soft shadow.
  - `.boot__mark::before` (the rim): `inset: 14px; background: url(../img/art/plate-rim.svg) center / contain no-repeat; animation: spin 9.6s linear infinite`.
  - `.boot__mark img` (the Q): `width: 76px; animation: dash 2.4s ease-in-out infinite`, with `@keyframes dash { 0%, 100% { transform: translateX(-6px) rotate(2.3deg); } 50% { transform: translateX(6px) rotate(-2.3deg); } }`.
  - `.boot__mark::after` (the sparkles): `content: ''; position: absolute; inset: -18px; background: url(../img/art/plate-sparkles.svg) center / contain no-repeat; animation: twinkle 2.4s ease-in-out infinite`, with `@keyframes twinkle { 50% { opacity: .4; transform: scale(.94); } }`.
  - In the reduced-motion block:
    - Take `.boot__mark::before` out of the 1.6 s spinner line.
    - Add `.boot__mark::before { animation: spin 9.6s linear infinite !important; }`.
    - Add `.boot__mark img, .boot__mark::after { animation: none !important; }`.
- [ ] **Step 3: Run to see the check fail.** `node --test test/art.test.mjs` → FAIL `missing img/art/plate-rim.svg`.
- [ ] **Step 4: Draw the two SVGs.**
  - `plate-rim.svg`: `viewBox="0 0 104 104"`. One circle with r 48, royal stroke 5 wide, round caps, and a `stroke-dasharray` that makes exactly 14 equal dashes (dash to gap about 3:2).
  - `plate-sparkles.svg`: `viewBox="0 0 168 168"`, plate centre (84, 84), r = 66. Four-point sparkles shaped like `sparklePath`:
    - royal at (84 + 0.92r, 84 − 0.78r), size 10
    - sky at (84 − 0.98r, 84 + 0.62r), size 7
    - bun at (84 + 0.78r, 84 + 0.95r), size 6
    - These are the app's 14/10/8 sizes scaled by 132/188.
- [ ] **Step 5: Check.** `node --test "test/*.test.mjs"` → `# fail 0`. Run `node tools/shots.mjs --only store-boot-1440`, `--only manage-boot-1440`, and both again with `--reduce`. Look for: a white plate with a dashed royal rim, the Q, three sparkles, and today's words underneath.
- [ ] **Step 6: Commit** `Website: the opening screen shows the brand's plate loader`: the five paths.

### Task 9: Website loading pictures for the board and the menu

**Files:**
- Create: `Products/img/art/board-skeleton-col.svg`, `Products/img/art/rows-skeleton.svg`
- Modify: `Products/css/store.css`

**Interfaces:**
- Consumes: `test/art.test.mjs` (Task 8) and `tools/shots.mjs` (Task 7).

- [ ] **Step 1: Add the rules** to `css/store.css`:
  - `#panel-orders .board__body > .owner-note::after { content: ''; display: block; height: 300px; margin-top: 16px; background: url(../img/art/board-skeleton-col.svg) left top / auto 100% space no-repeat; animation: pulse 1.4s ease-in-out infinite; }`
  - `#panel-menu .owner-note::after { content: ''; display: block; max-width: 720px; aspect-ratio: 720 / 232; margin: 16px auto 0; background: url(../img/art/rows-skeleton.svg) center / contain no-repeat; animation: pulse 1.4s ease-in-out infinite; }`
- [ ] **Step 2: Run to see the check fail.** `node --test test/art.test.mjs` → FAIL `missing img/art/board-skeleton-col.svg`.
- [ ] **Step 3: Draw.**
  - `board-skeleton-col.svg`: `viewBox="0 0 260 300"`. A paperDeep column (radius 20) with a heading bone and two white cards (radius 14), each with two mist bones.
  - `rows-skeleton.svg`: `viewBox="0 0 720 232"`. Four white rows (radius 14, 52 tall, 8 apart). Each has, in mist: a 36 px picture bone, a name bone, a price bone and a 44×26 switch bone.
- [ ] **Step 4: Check.** `node --test "test/*.test.mjs"` → `# fail 0`. Shots `store-board-loading-1440` and `store-menu-loading-1440`, with and without `--reduce`: the same "Loading…" words above faint columns or rows.
- [ ] **Step 5: Commit** `Website: the board and menu show faint placeholders while loading`: the three paths.

### Task 10: The street of shops on Home

**Files:**
- Create: `lib/widgets/street_scene_art.dart`
- Modify: `lib/home/home_screen.dart`
- Test: `test/home_scene_test.dart`

**Interfaces:**
- Consumes: `PlayOnce` and `BrandMotion.scene` (Task 1).
- Produces:
  - `StreetScenePainter({double progress = 1})`:
    - `static const designSize = Size(640, 300)`, scaled to fit.
    - Left to right: a café (sky and white striped awning, cup sign), the QuickServe shop (royal and white awning, chef-hat sign, tallest, in the centre), and a burger stand (bun awning, bun sign). Also a ground line with two bushes, two clouds and three logo sparkles.
    - Timeline, using `BrandMotion.window`: the awnings unroll from their top edge over 0–0.45 (staggered 0, 0.08, 0.16); steam curls rise from the café's cup over 0.3–0.8; the sparkles twinkle in over 0.5–1.
    - At progress 1, everything is in its resting pose.
    - `shouldRepaint` compares `progress`.
  - `HomeStreetScene()`:
    - `PlayOnce(duration: BrandMotion.scene)`, then `RepaintBoundary`, then `CustomPaint(painter: StreetScenePainter(progress: t))`.
    - Width is `min(available, 560)`; height is `width × 300 / 640`.
    - Wrapped in `IgnorePointer` and `ExcludeSemantics`.
  - Home's `ListView(padding: bottom 32, children)` becomes `CustomScrollView(slivers: [SliverList.list(children: <the same children>), SliverFillRemaining(hasScrollBody: false, child: Align(alignment: Alignment.bottomCenter, child: Padding(padding: EdgeInsets.fromLTRB(20, 24, 20, 12), child: HomeStreetScene())))])`.

- [ ] **Step 1: Write the failing tests** in `test/home_scene_test.dart`:

```dart
double progressOf(WidgetTester t) => (t.widget<CustomPaint>(find.descendant(
    of: find.byType(HomeStreetScene), matching: find.byType(CustomPaint))).painter!
    as StreetScenePainter).progress;
```

  Every test here except the small-phone one runs at 390×844 (`tester.view.physicalSize = const Size(390, 844) * 3`, `devicePixelRatio = 3`, `addTearDown(tester.view.reset)`), so the street is on screen and built.
  - `'the street plays once after Home arrives, then rests'`:
    - `testApp(home: const HomeScreen(), stores: FakeStoreRepository(stores: [sampleStore()]))`, `pump()` → `progressOf < 1`.
    - `pumpAndSettle()` → `progressOf == 1`, and `hasRunningAnimations` is false.
  - `'switching tabs and coming back does not replay it'`:
    - `testApp(home: const AppShell(), …)`, settle.
    - Tap 'Stores' inside the `NavigationBar`, settle. Tap 'Home', `pump()` → `progressOf == 1`.
  - `'reduce motion: the finished street at once'`: `pump()` → `progressOf == 1`, and `hasRunningAnimations` is false.
  - `'on a 390×844 phone it ends just above the bottom bar'`:
    - `AppShell`, `FakeAccountRepository.signedIn(verified: true)`, one store, settle.
    - `scene.bottom <= nav.top` and `nav.top - scene.bottom <= 16`, using `tester.getRect` of `HomeStreetScene` and `NavigationBar`.
  - `'small phone 360×640 as a guest: the street comes after the nudge card'`:
    - Settle, then `scrollUntilVisible(find.byType(HomeStreetScene), 200, scrollable: find.byType(Scrollable).first)`.
    - The scene's `top` is greater than the `bottom` of `find.text('Log in for faster checkout')`.
    - `tester.takeException()` is null.
  - `'large text (2.0): nothing overflows on Home'`: `AppShell` settled → `takeException()` is null.
- [ ] **Step 2: Run to see them fail.** `flutter test test/home_scene_test.dart` → `HomeStreetScene` isn't defined.
- [ ] **Step 3: Implement** the painter, then the scene widget, then Home's sliver layout.
- [ ] **Step 4: Run to see them pass.** `flutter test test/home_scene_test.dart test/home_orders_test.dart test/order_bar_test.dart test/widget_test.dart test/account_flow_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: a street of shops fills the bottom of Home, plays once`: the three paths.

### Task 11: The Orders tab when empty, and for guests

**Files:**
- Create: `lib/widgets/bag_receipt_art.dart`
- Modify: `lib/orders/orders_tab.dart`
- Test: `test/orders_empty_test.dart`

**Interfaces:**
- Consumes: `PlayOnce` and `BrandMotion.scene`.
- Produces:
  - `BagReceiptPainter({double progress = 1})`:
    - `designSize = Size(320, 260)`.
    - A white paper bag with a navy outline, a royal fold band and the chef-hat mark.
    - A receipt (white, navy outline, zig-zag top, three bone lines) rising out of the bag over 0–0.6 (`Curves.easeOutBack`).
    - Two sparkles over 0.4–1.
  - `BagReceiptArt({Key? key, double width = 200})`: `PlayOnce`, then `RepaintBoundary`, then `CustomPaint`. Size is width × 260/320. Wrapped in `IgnorePointer` and `ExcludeSemantics`.
  - In `orders_tab.dart`:
    - `_EmptyPage({required Widget child})`: `PageFrame(CustomScrollView(slivers: [SliverToBoxAdapter(PageHeader(title: 'Orders', subtitle: 'Your current and past orders.')), SliverFillRemaining(hasScrollBody: false, child: Center(child: Padding(padding: EdgeInsets.fromLTRB(24, 16, 24, 32), child: child)))]))`.
    - `_MessageCard` splits into `_MessageBody`, which holds today's texts and button unchanged, and the card around it.
    - `_NoOrders` and `_LogInCard` become `_EmptyPage(child: Column(mainAxisSize: MainAxisSize.min, children: [BagReceiptArt(), SizedBox(height: 16), _MessageBody(…today's words and button…)]))`.
    - `_Problem` keeps its card and icon.

- [ ] **Step 1: Write the failing tests** in `test/orders_empty_test.dart` (set up as in `test/orders_tab_test.dart`):
  - `'no orders: the bag drawing, the same words, and Browse stores still opens Stores'`:
    - One `BagReceiptArt` and `find.text('No orders yet. Your orders will show here.')`.
    - Tap `find.widgetWithText(FilledButton, 'Browse stores')` → `StoresScreen` shows.
  - `'guest: the drawing above the same words and Log in'`: `BagReceiptArt`, 'Log in to see your orders', and 'Orders are saved to your account, so you can follow them here.'
  - `'the drawing plays once; with reduce motion it shows finished'`: check the painter's `progress` the same way as in Task 10.
  - `'a load error keeps its card and has no drawing'`: `BagReceiptArt` finds nothing.
  - `'small phone and large text (2.0): the empty page fits'`: 360×640 at scale 2.0 → `takeException()` is null.
- [ ] **Step 2: Run to see them fail.** `flutter test test/orders_empty_test.dart` → `BagReceiptArt` isn't defined.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run to see them pass.** `flutter test test/orders_empty_test.dart test/orders_tab_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: the empty Orders tab shows a bag-and-receipt drawing`: the three paths.

### Task 12: The empty board and empty menus

**Files:**
- Create: `lib/widgets/counter_bell_art.dart`
- Modify:
  - `lib/widgets/storefront_art.dart`
  - `lib/store_side/side_parts.dart`
  - `lib/store_side/orders_board.dart` (the empty branch)
  - `lib/store_side/menu_switches.dart` (the empty branch)
  - `lib/stores/store_screen.dart` (`_Message`)
- Test: `test/empty_art_test.dart`

**Interfaces:**
- Produces:
  - `CounterBellPainter({double progress = 1})`:
    - `designSize = Size(340, 240)`.
    - A counter top (navy outline, a paperDeep front with a royal stripe).
    - A service bell (royal dome on a white base). The bell is drawn from fixed coordinates and never reads `progress`, so it never moves and can't look like a new order.
    - A takeaway cup (white, royal sleeve, chef-hat mark) with two steam curls that rise and fade over 0.2–0.9.
    - Two sparkles over 0.5–1.
  - `CounterBellArt({Key? key, double width = 220})`: built like `BagReceiptArt`.
  - `SimpleStorefrontArt({Key? key, double width = 200})` in `storefront_art.dart`: `CustomPaint(painter: StorefrontPainter(simple: true))`, width × 355/610, still. Wrapped in `IgnorePointer` and `ExcludeSemantics`.
  - `SideEmpty({Key? key, required String text, Widget? art})` in `side_parts.dart`: centred, scrolls when short, padding 24. Shows `art`, a 16 px gap, then the text in `SideNote`'s style.
- Changes on screen:
  - Board empty: `SideEmpty(text: 'No orders right now. New orders ring while this screen is open.', art: CounterBellArt())`.
  - Menu empty: `SideEmpty(text: 'No items on the menu yet.', art: SimpleStorefrontArt())`.
  - `_Message({…, bool art = false})`: when true, `SimpleStorefrontArt(width: 180)` above the title. 'No products yet.' passes `art: true`.

- [ ] **Step 1: Write the failing tests** in `test/empty_art_test.dart` (set up as in `test/orders_board_test.dart` and `test/store_page_test.dart`):
  - `'empty board: the counter drawing above the same line, then it rests'`: `CounterBellArt`, the exact text, and after `pumpAndSettle()` `hasRunningAnimations` is false.
  - `'search with no match: the plain line, no drawing'`: one order, `enterText(find.byType(TextField), 'ZZZ')`, `pump()` → 'No orders with that code.' shows and `CounterBellArt` finds nothing.
  - `'empty menus show the small storefront'`:
    - `MenuSwitches` with an empty menu → `SimpleStorefrontArt` and 'No items on the menu yet.'
    - `StoreScreen` with an empty menu → `SimpleStorefrontArt` and 'No products yet.'
  - `'large text (2.0) on a 360×640 screen: the empty board fits'`: `takeException()` is null.
- [ ] **Step 2: Run to see them fail.** `flutter test test/empty_art_test.dart` → `CounterBellArt` isn't defined.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run to see them pass.** `flutter test test/empty_art_test.dart test/orders_board_test.dart test/store_side_test.dart test/store_page_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: empty boards and menus show small drawings`: the seven paths.

### Task 13: A faint fork behind short lists

**Files:**
- Modify:
  - `lib/widgets/page_parts.dart`
  - `lib/stores/stores_screen.dart`
  - `lib/orders/orders_tab.dart` (`_Page` only)
  - `lib/about/about_screen.dart`
  - `lib/store_side/orders_board.dart` (the list state)
- Test: `test/fork_watermark_test.dart`

**Interfaces:**
- Produces:
  - `ForkWatermark({Key? key, double size = 150})`: built like `HatWatermark`, using `ShapeWatermarkPainter(build: forkPath, color: Brand.skyLight.withValues(alpha: 0.85), stroke: 6)`, rotated −0.1. Wrapped in `IgnorePointer` and `ExcludeSemantics`.
  - `PageFrame({Key? key, required Widget child, bool watermark = false})`: when true, `Positioned(left: -28, bottom: 16, child: ForkWatermark())` sits under `child`, behind the scrolling content.
- Where:
  - `watermark: true` on Stores (the loaded list), the Orders tab's `_Page`, and About.
  - On the board's list, a `Stack` with the same `Positioned` fork under the `ListView`.
  - Home, the empty pages and the placeholders keep no fork.

- [ ] **Step 1: Write the failing tests** in `test/fork_watermark_test.dart`:
  - `'short lists show a faint fork behind them'`: one `ForkWatermark` on each of: `StoresScreen` with one store, `OrdersTab` with one order, `AboutScreen`, and `OrdersBoard` with one order.
  - `'Home, the empty Orders page and the loading Stores page have no fork'`: `ForkWatermark` finds nothing.
- [ ] **Step 2: Run to see them fail.** `flutter test test/fork_watermark_test.dart` → `ForkWatermark` isn't defined.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run to see them pass.** `flutter test test/fork_watermark_test.dart test/stores_test.dart test/orders_tab_test.dart test/orders_board_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: a faint fork outline sits behind short lists`: the six paths.

### Task 14: Website sign-in and sign-up art panel

**Files:**
- Create: `Products/img/art/street-on-navy.svg`
- Modify: `Products/css/styles.css`

**Interfaces:**
- Consumes: Task 10's drawing (`StreetScenePainter`, design coordinates 640×300).

- [ ] **Step 1: Add the rules**, all inside `@media (min-width: 1100px)`:
  - `.view--center:has(> .auth) { grid-template-columns: minmax(0, 1fr) minmax(0, 420px); gap: 56px; width: min(100%, 1180px); margin-inline: auto; }`
  - `.view--center:has(> .auth)::before { content: ''; align-self: stretch; justify-self: stretch; min-height: 560px; border-radius: 28px; background: #052965 url(../img/art/street-on-navy.svg) center 72% / 86% auto no-repeat; animation: art-in 600ms cubic-bezier(.16,1,.3,1) both; }`
  - `@keyframes art-in { from { opacity: 0; transform: translateY(16px); } }`
  - These rules never set `display`, so hidden views stay hidden. The panel is `::before`, so it sits on the left and the form on the right. Below 1100 px nothing changes. This applies to `/store`, `/manage` and `signup.html`.
- [ ] **Step 2: Run to see the check fail.** `node --test test/art.test.mjs` → FAIL `missing img/art/street-on-navy.svg`.
- [ ] **Step 3: Draw `street-on-navy.svg`:** Task 10's street at progress 1 (`viewBox="0 0 640 300"`, same shapes and coordinates), recoloured for a navy ground. Outlines are white or sky, there's no background rectangle, and the sparkles are inside.
- [ ] **Step 4: Check.** `node --test "test/*.test.mjs"` → `# fail 0`. Shots:
  - `signup-1440`, `store-login-1440` and `manage-login-1440`: the panel on the left, today's form on the right.
  - `signup-1024`, `signup-390` and `store-login-390`: the same as the "before" set.
- [ ] **Step 5: Commit** `Website: sign-in and sign-up show the street drawing on wide screens`: the two paths.

### Task 15: Website empty board, column trays and corner swoosh

**Files:**
- Create: `Products/img/art/counter-bell.svg`, `Products/img/art/swoosh-corner.svg`
- Modify: `Products/css/store.css`

**Interfaces:**
- Consumes: Task 12's drawing (`CounterBellPainter`, 340×240).

- [ ] **Step 1: Add the rules** to `css/store.css`:
  - `#panel-orders .board__tools:has(.search__input:placeholder-shown) ~ .board__body > .board__empty { min-height: 360px; display: grid; place-content: center; }`
  - The same selector with `::before`: `{ content: ''; display: block; width: 220px; aspect-ratio: 340 / 240; margin: 0 auto 16px; background: url(../img/art/counter-bell.svg) center / contain no-repeat; }`. It stays still. The no-match note has text in the search box, and the menu panel isn't `#panel-orders`, so neither gets the drawing.
  - `.board__none`: add `padding: 20px 12px; border: 2px dashed var(--line-strong); border-radius: var(--r-md); text-align: center;`. Keep today's margin, font and colour.
  - `@media (min-width: 760px) { body:is([data-view="store"], [data-view="unlinked"], [data-view="pick"], [data-view="problem"])::after { content: ''; position: fixed; right: 0; bottom: 0; z-index: -1; width: min(38vw, 460px); aspect-ratio: 460 / 300; background: url(../img/art/swoosh-corner.svg) right bottom / contain no-repeat; pointer-events: none; } }`. `html` has no background, so the swoosh sits above the page colour and below all content.
- [ ] **Step 2: Run to see the check fail.** `node --test test/art.test.mjs` → FAIL `missing img/art/counter-bell.svg`.
- [ ] **Step 3: Draw.**
  - `counter-bell.svg`: Task 12's drawing at progress 1 (`viewBox="0 0 340 240"`).
  - `swoosh-corner.svg`: the brand's brush swoosh (as in `BrandSwoosh`/`brushStroke`) sweeping in from the bottom-right corner, in skyLight with one sky stroke (`viewBox="0 0 460 300"`).
- [ ] **Step 4: Check.** `node --test "test/*.test.mjs"` → `# fail 0`. Shots:
  - `store-board-empty-1440`: the drawing above the same sentence, and the swoosh at the bottom right.
  - `store-board-search-1440`: no drawing.
  - `store-board-busy-1440`: dashed trays around "None", and the cards cover the swoosh.
  - `store-board-empty-390`: the drawing, no swoosh.
- [ ] **Step 5: Commit** `Website: the empty board gets a drawing, empty columns a dashed tray`: the three paths.

### Task 16: A street drawing on the landing page

**Files:**
- Create: `Products/img/art/street.svg`
- Modify: `Products/index.html` (one `<img>`), `Products/css/landing.css`

**Interfaces:**
- Consumes: Task 10's drawing.

- [ ] **Step 1: Add the picture and its rules.**
  - In `index.html`, as the last child of `.stores__head`: `<img class="stores__art" src="img/art/street.svg" alt="" width="380" height="178" loading="lazy" decoding="async">`.
  - In `landing.css`: `.stores__art { display: block; width: 100%; max-width: 380px; height: auto; margin-top: 40px; }`.
  - Inside the existing `@media (max-width: 1023px)` block, where the section becomes one column: `.stores__art { display: none; }`.
- [ ] **Step 2: Run to see the check fail.** `node --test test/art.test.mjs` → FAIL `missing img/art/street.svg`.
- [ ] **Step 3: Draw `street.svg`:** Task 10's street at progress 1 (`viewBox="0 0 640 300"`) in its normal colours, with no background.
- [ ] **Step 4: Check.** `node --test "test/*.test.mjs"` → `# fail 0`; `public-pages` and `landing-owners` stay green. Shots: `landing-1440` shows the drawing under "N stores so far"; `landing-390` doesn't show it.
- [ ] **Step 5: Commit** `Website: the landing page's store list gets the street drawing`: the three paths.

### Task 17: Press feedback and the order bar

**Files:**
- Modify:
  - `lib/widgets/store_card.dart` (`PressScale` around the `Card`)
  - `lib/stores/store_screen.dart` (`PressScale` around `_ProductTile`'s `Card`)
  - `lib/order/order_bar.dart`
- Test: `test/press_and_bar_test.dart`

**Interfaces:**
- Consumes: `PressScale`, `BumpOnChange`, `BrandMotion.settle` and `brandDuration`.
- Produces, in `OrderBar.build`:
  - An `AnimatedSwitcher(duration: brandDuration(context, BrandMotion.settle))` keyed only on whether the bar shows (`ValueKey(visible)`), so a count change never cross-fades two bars.
  - The bar's transition slides up 24 px with `Curves.easeOutCubic` and fades in. It is the size of a card, so the fade is allowed.
  - The bag icon is wrapped in `BumpOnChange(value: cart.count, …)`.

- [ ] **Step 1: Write the failing tests** in `test/press_and_bar_test.dart`:
  - `'a store card presses in and still opens its store'`:
    - `StoreCard(store: sampleStore())` in a 164×240 box. Start a gesture on it and `pump(BrandMotion.press)` → the `AnimatedScale` under the `StoreCard` is at `BrandMotion.pressScale`.
    - `up()` and settle → `StoreScreen` shows.
  - `'the order bar slides up when the first item goes in'`:
    - A store page with an empty cart. `CartScope.read(tester.element(find.byType(StoreScreen))).add(store, const OrderLine(id: 'a', productId: 'latte', name: 'Iced Latte', basePrice: 98))`.
    - `pump()`, then `pump(BrandMotion.settle ~/ 3)` → read the `dy` of `find.widgetWithText(FilledButton, '1 item · ₱98 · View order')`.
    - `pumpAndSettle()` → the final `dy` is smaller than the mid-way one.
  - `'a second item makes the bag hop; the bar's words never double'`: add a line, `pump()` → `find.textContaining('View order')` finds one widget and `hasRunningAnimations` is true. Then settle.
  - `'reduce motion: the bar is simply there'`: add a line, `pump()` → the bar's text shows and `hasRunningAnimations` is false.
- [ ] **Step 2: Run to see them fail.** `flutter test test/press_and_bar_test.dart` → FAIL: no `AnimatedScale` under `StoreCard`, and the bar doesn't move.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run to see them pass.** `flutter test test/press_and_bar_test.dart test/order_bar_test.dart test/store_page_test.dart test/product_sheet_test.dart test/stores_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: cards press in, the order bar slides up and its bag hops`: the four paths.

### Task 18: Motion on the order tracking screen

**Files:**
- Create: `lib/widgets/sparkle_burst.dart`
- Modify:
  - `lib/widgets/micro_motion.dart` (adds `PulseRing`)
  - `lib/orders/order_parts.dart` (`OrderSteps`, `_Step`)
  - `lib/orders/order_track_screen.dart` (the headline)
- Test: `test/tracking_motion_test.dart`

**Interfaces:**
- Consumes: `BumpOnChange`, `BrandMotion.pulse`, `pulses` and `settle`.
- Produces:
  - `PulseRing({Key? key, required Widget child})`:
    - A ring around `child` that grows from 22 to 40 px across, royal, going from alpha 0.35 to 0.
    - It plays `BrandMotion.pulses` times over `BrandMotion.pulse` each, then it's gone.
    - It is painted behind the child (no layers). With reduce motion, nothing.
  - `SparkleBurst({Key? key, required bool active, required Widget child})`, with a public `SparkleBurstState` (`bool get playing`):
    - It plays once when `active` is true at the first build, or turns from false to true.
    - Six sparkles (royal, sky and bun, alternating) move out 28 px from the child's centre while fading, over 900 ms.
    - The child scales 1 → 1.04 → 1 over the first 400 ms.
    - It is painted with a foreground `CustomPaint`. It doesn't repeat while `active` stays true. With reduce motion, nothing.
  - `_Step` gets `ready` (true for index 3).
    - Its highlight becomes an `AnimatedContainer` (`BrandMotion.settle`).
    - The 22 px dot is wrapped in `BumpOnChange(value: done)`.
    - When the step is current and current ≠ 4 (Picked up), the dot sits in a `PulseRing`.
    - On the Ready step, the dot sits in `SparkleBurst(active: now)`.
  - Headline: `AnimatedSwitcher(duration: brandDuration(context, BrandMotion.settle), child: Text(order.headline, key: ValueKey(order.headline), …))`.

- [ ] **Step 1: Write the failing tests** in `test/tracking_motion_test.dart` (set up as in `test/order_track_test.dart`, changing the order with `world.orders.put('o1', sampleOrder(status: …))`). Open the screen with `pumpWidget` and two `pump()`s, not the file's settling helper, which would wait the pulse out:
  - `'the current step pulses three times, then rests'`: open a `'preparing'` order, `pump()` → one `PulseRing` and `hasRunningAnimations` is true. `pump(BrandMotion.pulse * BrandMotion.pulses + const Duration(milliseconds: 100))` → false.
  - `'a status change starts the pulse once on the new step and bursts Ready'`:
    - After it rests, put `'ready'` and `pump()` → `tester.state<SparkleBurstState>(find.byType(SparkleBurst)).playing` is true.
    - `pumpAndSettle()` → `playing` is false, `hasRunningAnimations` is false, and `find.text('Ready for pickup at Drip & Co')` finds one widget.
  - `'the burst does not replay when something else changes'`: on a ready order, put it again with a payment change, `pump()` → `playing` is false.
  - `'opening an order that is already ready bursts once'`: first `pump()` → `playing` is true.
  - `'picked up: no pulse'`: a `'pickedUp'` order → `PulseRing` finds nothing.
  - `'reduce motion: steps change without any motion'`: put `'ready'`, `pump()` → `hasRunningAnimations` is false.
- [ ] **Step 2: Run to see them fail.** `flutter test test/tracking_motion_test.dart` → `PulseRing` isn't defined.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run to see them pass.** `flutter test test/tracking_motion_test.dart test/order_track_test.dart test/orders_tab_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: tracking steps pulse, tick and sparkle when an order is ready`: the five paths.

### Task 19: A short glow when a new order arrives on the store side

**Files:**
- Modify: `lib/widgets/micro_motion.dart` (adds `ArrivalGlow`), `lib/store_side/orders_board.dart`
- Test: `test/board_glow_test.dart`

**Interfaces:**
- Consumes: `BrandMotion.glow`.
- Produces:
  - `ArrivalGlow({Key? key, required bool play, required Widget child})`:
    - It reads `play` only in `initState`.
    - When true, it paints a `Brand.bun` wash behind the child, from alpha 0.28 to 0 (easeOut) over `BrandMotion.glow`, and then nothing.
    - It is painted with a `CustomPaint` (no `Opacity`). With reduce motion, nothing.
  - In `_OrdersBoardState`, UI-only fields, kept up to date in `build` after `orders` is known:

```dart
Set<String>? _drawnIds; // every order id the board has listed so far
String? _drawnFor;      // the store those ids belong to
// in build, once orders != null:
if (_drawnFor != widget.storeId) { _drawnIds = null; _drawnFor = widget.storeId; }
final fresh = _drawnIds == null ? const <String>{} : {for (final o in orders) if (!_drawnIds!.contains(o.id)) o.id};
_drawnIds = {...?_drawnIds, for (final o in orders) o.id};
```

    Each `_BoardRow(key: ValueKey(order.id), glow: fresh.contains(order.id), …)` wraps its content in `ArrivalGlow(play: glow)`. `_onOrders`, `_seen` and the ringing are not touched.

- [ ] **Step 1: Write the failing tests** in `test/board_glow_test.dart` (set up as in `test/orders_board_test.dart`; `glowing` = `find.byWidgetPredicate((w) => w is ArrivalGlow && w.play)`):
  - `'orders already there when the board opens do not glow'`: two orders, settle → `glowing` finds nothing.
  - `'a new order glows once'`: put `'o3'`, `pump()` → `glowing` finds one widget, and `hasRunningAnimations` is true. `pumpAndSettle()` → false.
  - `'a rebuild does not glow again'`: after that, type `'P'` in the search box and clear it, `pump()` → `glowing` finds nothing.
  - `'an order moving to another column does not glow'`: put `'o1'` again with status `'confirmed'`, `pump()` → `glowing` finds nothing.
  - `'reduce motion: no glow'`: a new order, `pump()` → `hasRunningAnimations` is false.
- [ ] **Step 2: Run to see them fail.** `flutter test test/board_glow_test.dart` → `ArrivalGlow` isn't defined.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run to see them pass.** `flutter test test/board_glow_test.dart test/orders_board_test.dart test/store_side_test.dart` → `All tests passed!`
- [ ] **Step 5: Commit** `App: a new order glows orange once on the store's board`: the three paths.

### Task 20: Website press feedback

**Files:**
- Modify: `Products/css/store.css`, `Products/css/styles.css`

- [ ] **Step 1: Add press states** only where none exists today (buttons and `.jump__chip` already have them):
  - `.order-card:active, .pick__store:active { transform: scale(.98); }`, adding `transform var(--fast) var(--ease)` to their `transition`.
  - `.store-card:active { transform: translateY(0) scale(.98); }`, replacing today's `translateY(0)`.
  - The reduced-motion block's zeroed transitions already make these snap.
- [ ] **Step 2: Check.**
  - `node --test "test/*.test.mjs"` → `# fail 0`.
  - By hand on `node tools/serve.mjs`: press and hold a store card on the landing page and an order card on the board shots' markup. Each shrinks slightly and springs back, and a tap still opens it.
- [ ] **Step 3: Commit** `Website: cards press in slightly when clicked`: the two paths.

### Task 21: Final pass

**Files:**
- Modify: `tool/screens_test.dart` (shots 27–36), `Products/README.md` (the motion paragraph)
- Create: `design/screens/27_…` to `36_…` PNGs

- [ ] **Step 1: Run every check.**
  - `flutter analyze` → `No issues found!`
  - `flutter test` → `All tests passed!`
  - In `Products/`, `node --test "test/*.test.mjs"` → `# fail 0`.
  - The guard from Global Constraints prints nothing.
- [ ] **Step 2: Check the words.** This must print nothing except import paths:

```bash
git diff -U0 store-owner-website...HEAD -- lib Products/*.html \
  | grep '^-[^-]' | grep -oE "'[^']{3,}'|\"[^\"]{3,}\"" | sort -u \
  | while IFS= read -r s; do grep -rqF -- "${s:1:-1}" lib Products/*.html || echo "gone: $s"; done
```

- [ ] **Step 3: App shots.** Add these to `tool/screens_test.dart` with its `_show` and `_shoot` (give `_show` an optional `stores:` if it has none):
  - `27_stores_loading`: `AppShell(initialTab: AppTab.stores)` with `HeldStoreRepository`.
  - `28_menu_loading`: `StoreScreen` with `HeldStoreRepository`.
  - `29_orders_loading`: `Scaffold(body: SideLoading(text: 'Loading orders…', placeholder: OrderRowsSkeleton()))`.
  - `30_order_loading`: `Scaffold(body: WaitingState(text: 'Loading your order…'))`.
  - `31_home_scene`: signed in, one store.
  - `32_orders_empty`
  - `33_board_empty`
  - `34_board_busy`: three orders.
  - `35_order_ready`
  - `36_home_small_phone`: guest at 360×640.

  Waits settle at the loading cap with the bones still showing. Run `flutter test tool/screens_test.dart --update-goldens` and look at each new PNG.
- [ ] **Step 4: Website shots.** Run `node tools/shots.mjs` and `node tools/shots.mjs --reduce`. Compare with `../build/web-shots/before/`: the changes are only the ones from Tasks 8, 9 and 14–16, and the `-reduce` set shows still frames.
- [ ] **Step 5: Check on the phone.**
  - If the Honor phone shows in `flutter devices`, run `flutter run --profile`.
  - With the performance overlay on, watch Home's street, the Stores placeholders, the tracking pulse and the board glow. There should be no red bars.
  - If no phone is connected, say so in the hand-off rather than skipping it silently.
- [ ] **Step 6: Update `Products/README.md`** (the motion paragraph):
  - With reduce motion, nothing moves except the opening plate's dashed rim, which keeps turning slowly.
  - Loading pictures, the empty-board drawing and the sign-in panel are CSS plus SVGs in `img/art/`.
  - `tools/shots.mjs` takes screenshots of them.
- [ ] **Step 7: Commit** `App and website: screenshots and notes for the new motion and drawings`: `tool/screens_test.dart`, the ten new `design/screens/` PNGs, and `Products/README.md`.
