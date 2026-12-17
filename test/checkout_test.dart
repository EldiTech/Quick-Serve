import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/account/account.dart';
import 'package:quickserve/auth/login_screen.dart';
import 'package:quickserve/order/cart.dart';
import 'package:quickserve/order/checkout_screen.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/order/order_repository.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';
import 'package:quickserve/stores/store_repository.dart';
import 'package:quickserve/theme/app_theme.dart';

import 'support/fake_accounts.dart';
import 'support/fake_orders.dart';

const _colors = [Color(0xFF3F74CC), Color(0xFF1D4FA3)];

Store _store({
  bool hours = true,
  int leadDays = 0,
  String note = '',
  bool gcash = true,
  bool paused = false,
}) => Store(
  'Drip & Co',
  'Beverages',
  _colors,
  id: 'drip-and-co',
  hours: hours
      ? {for (var d = 1; d <= 7; d++) d: const OpenHours(480, 1260)}
      : null,
  leadDays: leadDays,
  note: note,
  paused: paused,
  gcash: gcash
      ? const GcashInfo(
          qrImageId: 'qr1',
          number: '09171234567',
          name: 'Juan D.',
        )
      : null,
);

const _menu = [
  Product(id: 'latte', name: 'Iced Latte', price: 98),
  Product(id: 'rice', name: 'Chicken Rice', price: 88),
];

class _Shop implements StoreRepository {
  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;

  _Shop([this.menu, this.stores]);

  /// A live menu the test can change; the fixed one when null.
  final Stream<List<Product>>? menu;

  /// Later changes to the stores, as the real one gives them.
  final Stream<List<Store>>? stores;

  /// How many times the menu fails to load before it loads.
  var menuFails = 0;

  @override
  Stream<List<Store>> watchStores() => stores ?? const Stream.empty();

  @override
  Stream<List<Product>> watchMenu(String storeId) {
    if (menuFails > 0) {
      menuFails--;
      return Stream.error(Exception('offline'));
    }
    return menu ?? Stream.value(_menu);
  }
}

// Tuesday 15 Dec 2026, 1:07 PM in Manila.
final _now = DateTime.utc(2026, 12, 15, 5, 7);

class _World {
  _World(this.accounts, this.orders, this.storage);
  final FakeAccountRepository accounts;
  final FakeOrderRepository orders;
  final MemoryCartStorage storage;
}

Future<_World> _open(
  WidgetTester tester, {
  Store? store,
  FakeAccountRepository? accounts,
  DateTime Function()? clock,
  Stream<List<Product>>? menu,
  Stream<List<Store>>? stores,
  int menuFails = 0,
}) async {
  final world = _World(
    accounts ?? FakeAccountRepository.signedIn(phone: '09171234567'),
    FakeOrderRepository(),
    MemoryCartStorage()
      ..saved = jsonEncode(
        const OrderDraft(
          storeId: 'drip-and-co',
          storeName: 'Drip & Co',
          lines: [
            OrderLine(
              id: 'a',
              productId: 'latte',
              name: 'Iced Latte',
              basePrice: 98,
            ),
            OrderLine(
              id: 'b',
              productId: 'rice',
              name: 'Chicken Rice',
              basePrice: 88,
            ),
          ],
        ).toJson(),
      ),
  );
  final shown = store ?? _store();
  await tester.pumpWidget(
    AccountScope(
      repository: world.accounts,
      child: StoreScope(
        repository: _Shop(menu, stores)..menuFails = menuFails,
        child: CartScope(
          storage: world.storage,
          child: OrderScope(
            repository: world.orders,
            child: MaterialApp(
              theme: buildQuickServeTheme(),
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CheckoutScreen(
                            store: shown,
                            now: clock ?? () => _now,
                          ),
                        ),
                      ),
                      child: const Text('Order screen'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Order screen'));
  await tester.pumpAndSettle();
  return world;
}

Finder get _place => find.widgetWithText(FilledButton, 'Place order · ₱186');

CartController _cart(WidgetTester tester) =>
    CartScope.read(tester.element(find.byType(MaterialApp)));

/// Frame by frame for two seconds: long enough for a page to close (a
/// spinner keeps pumpAndSettle from ever settling).
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapPlace(WidgetTester tester) async {
  await tester.tap(_place);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('open now: ASAP is offered, about 15 min', (tester) async {
    await _open(tester);
    expect(find.text('As soon as possible'), findsOneWidget);
    expect(find.text('about 15 min'), findsOneWidget);
    expect(find.text('Ana Santos'), findsOneWidget);
    expect(find.text('09171234567'), findsOneWidget);
  });

  testWidgets('a store that needs notice offers tomorrow, not ASAP', (
    tester,
  ) async {
    await _open(tester, store: _store(leadDays: 1));
    expect(find.text('As soon as possible'), findsNothing);
    expect(find.text('Tomorrow'), findsOneWidget);
    expect(find.text('8:15 AM'), findsOneWidget);
  });

  testWidgets('a store without hours cannot take the order', (tester) async {
    await _open(tester, store: _store(hours: false));
    expect(
      find.text(
        "Drip & Co hasn't set its pickup hours yet, so it can't take orders in the app.",
      ),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(_place).onPressed, isNull);
  });

  testWidgets('a paused store cannot take the order', (tester) async {
    await _open(tester, store: _store(paused: true));
    expect(
      find.text("Drip & Co isn't taking orders right now."),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(_place).onPressed, isNull);
  });

  testWidgets('a store without GCash cannot take the order', (tester) async {
    await _open(tester, store: _store(gcash: false));
    expect(
      find.text(
        "Drip & Co hasn't set up GCash yet, so it can't take orders in the app.",
      ),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(_place).onPressed, isNull);
  });

  testWidgets('checkout says payment comes after placing the order', (
    tester,
  ) async {
    await _open(tester);
    final line = find.text("You'll pay with GCash after you place the order.");
    await tester.scrollUntilVisible(
      line,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(line, findsOneWidget);
    expect(tester.widget<FilledButton>(_place).onPressed, isNotNull);
  });

  testWidgets("the store's terms must be ticked", (tester) async {
    final world = await _open(
      tester,
      store: _store(note: 'A 50% downpayment confirms the order.'),
    );
    expect(find.text('A 50% downpayment confirms the order.'), findsOneWidget);
    await _tapPlace(tester);
    expect(world.orders.calls, 0);
    expect(
      find.text("Tick the box to agree to the store's terms."),
      findsOneWidget,
    );
    final box = find.text("I've read the store's terms");
    await tester.ensureVisible(box);
    await tester.tap(box);
    await tester.pumpAndSettle();
    await _tapPlace(tester);
    expect(world.orders.calls, 1);
    final sent = world.orders.placed.values.single;
    expect(sent['termsAccepted'], isTrue);
  });

  testWidgets('logged out: Place order asks to log in, then comes back', (
    tester,
  ) async {
    final accounts = FakeAccountRepository()
      ..addAccount(
        name: 'Ana Santos',
        email: 'ana@example.com',
        password: 'secret-pass',
        phone: '09171234567',
      );
    final world = await _open(tester, accounts: accounts);
    await _tapPlace(tester);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(world.orders.calls, 0);

    await accounts.logIn(email: 'ana@example.com', password: 'secret-pass');
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(CheckoutScreen), findsOneWidget);
    expect(find.text('Ana Santos'), findsOneWidget);
    expect(_cart(tester).draft!.lines, hasLength(2));
  });

  testWidgets('an unconfirmed email: Place order says to confirm it first '
      'and sends nothing; Resend link sends one', (tester) async {
    final accounts = FakeAccountRepository.signedIn(
      phone: '09171234567',
      verified: false,
    );
    final world = await _open(tester, accounts: accounts);
    await _tapPlace(tester);
    expect(find.text('Confirm your email to order'), findsOneWidget);
    expect(find.textContaining('ana@example.com'), findsOneWidget);
    expect(world.orders.calls, 0);

    await tester.tap(find.text('Resend link'));
    await tester.pumpAndSettle();
    expect(accounts.verificationLinksSent, 1);
    expect(find.text('Confirm your email to order'), findsNothing);
    expect(find.text('Link sent to ana@example.com.'), findsOneWidget);
    expect(find.byType(CheckoutScreen), findsOneWidget);
    expect(world.orders.calls, 0);
  });

  testWidgets('an email confirmed in another window: Place order notices '
      'and sends', (tester) async {
    final accounts = FakeAccountRepository.signedIn(
      phone: '09171234567',
      verified: false,
    );
    final world = await _open(tester, accounts: accounts);
    accounts.confirmEmailElsewhere('ana@example.com');
    await _tapPlace(tester);
    expect(find.text('Confirm your email to order'), findsNothing);
    expect(world.orders.calls, 1);
  });

  testWidgets('a profile with no phone must add one before sending', (
    tester,
  ) async {
    final world = await _open(
      tester,
      accounts: FakeAccountRepository.signedIn(phone: ''),
    );
    await _tapPlace(tester);
    expect(find.text('Enter your phone number'), findsOneWidget);
    expect(world.orders.calls, 0);
  });

  testWidgets('a double tap sends once', (tester) async {
    final world = await _open(tester);
    world.orders.hold = Completer<void>();
    await tester.tap(_place);
    await tester.pump();
    await tester.tap(find.byType(FilledButton).last, warnIfMissed: false);
    await tester.pump();
    expect(world.orders.calls, 1);
    world.orders.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Order sent to Drip & Co'), findsOneWidget);
  });

  testWidgets('no connection: the order is kept, and Try again sends it once', (
    tester,
  ) async {
    final world = await _open(tester);
    world.orders.failNext = 1;
    await _tapPlace(tester);
    expect(find.text(notSentMessage), findsOneWidget);
    expect(_cart(tester).draft!.lines, hasLength(2));
    final id = _cart(tester).draft!.orderId;
    expect(id, isNotNull);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Order sent to Drip & Co'), findsOneWidget);
    expect(world.orders.placed.keys, [id]);
    expect(world.orders.calls, 2);
    expect(_cart(tester).draft, isNull);
  });

  testWidgets("a store that pauses after a failed send: Try again can't send", (
    tester,
  ) async {
    final stores = StreamController<List<Store>>.broadcast();
    final world = await _open(tester, stores: stores.stream);
    world.orders.failNext = 1;
    await _tapPlace(tester);
    expect(find.text(notSentMessage), findsOneWidget);

    stores.add([_store(paused: true)]);
    await tester.pumpAndSettle();
    expect(
      find.text("Drip & Co isn't taking orders right now."),
      findsOneWidget,
    );
    final retry = find.widgetWithText(TextButton, 'Try again');
    if (retry.evaluate().isNotEmpty) {
      expect(tester.widget<TextButton>(retry).onPressed, isNull);
    }
    expect(world.orders.calls, 1);
    await stores.close();
  });

  testWidgets('the sent order is ASAP, at the total on screen', (tester) async {
    final world = await _open(tester);
    await _tapPlace(tester);
    final sent = world.orders.placed.values.single;
    expect(sent['total'], 186);
    expect((sent['pickup'] as Map)['asap'], isTrue);
    expect(
      (sent['pickup'] as Map)['at'],
      Timestamp.fromDate(_now.add(const Duration(minutes: 15))),
    );
    expect(sent['customer'], {'name': 'Ana Santos', 'phone': '09171234567'});
    expect(find.text('Order sent to Drip & Co'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Order screen'), findsOneWidget);
  });

  testWidgets("the back button can't leave while sending", (tester) async {
    final world = await _open(tester);
    world.orders.hold = Completer<void>();
    await tester.tap(_place);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await _frames(tester);
    expect(find.byType(CheckoutScreen), findsOneWidget);
    world.orders.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Order sent to Drip & Co'), findsOneWidget);
    expect(_cart(tester).draft, isNull);
  });

  testWidgets('an item selling out mid-send leaves no sent order behind', (
    tester,
  ) async {
    final menu = StreamController<List<Product>>.broadcast();
    final world = await _open(tester, menu: menu.stream);
    menu.add(_menu);
    await tester.pumpAndSettle();
    world.orders.hold = Completer<void>();
    await tester.tap(_place);
    await tester.pump();
    menu.add(const [
      Product(id: 'latte', name: 'Iced Latte', price: 98, available: false),
      Product(id: 'rice', name: 'Chicken Rice', price: 88),
    ]);
    await _frames(tester);
    expect(find.byType(CheckoutScreen), findsOneWidget);
    world.orders.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Order sent to Drip & Co'), findsOneWidget);
    expect(_cart(tester).draft, isNull);
    await menu.close();
  });

  testWidgets(
    'checkout closed mid-send: the sent order still leaves the phone',
    (tester) async {
      final world = await _open(tester);
      world.orders.hold = Completer<void>();
      await tester.tap(_place);
      await tester.pump();
      Navigator.of(tester.element(find.byType(CheckoutScreen))).pop();
      await _frames(tester);
      world.orders.hold!.complete();
      await _frames(tester);
      expect(world.orders.placed, hasLength(1));
      expect(_cart(tester).draft, isNull);
    },
  );

  testWidgets('an order that reached the store late shows what was sent', (
    tester,
  ) async {
    final world = await _open(tester);
    world.orders.commitThenFail = 1;
    await _tapPlace(tester);
    expect(find.text(notSentMessage), findsOneWidget);
    // The customer changes the order, then tries again.
    _cart(tester).remove('b');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Place order · ₱98'));
    await tester.pumpAndSettle();
    expect(find.text('Order sent to Drip & Co'), findsOneWidget);
    expect(
      find.text('This order had already reached Drip & Co, as shown here.'),
      findsOneWidget,
    );
    expect(find.text('Chicken Rice × 1'), findsOneWidget);
    expect(find.text('₱186'), findsOneWidget);
    expect(world.orders.placed, hasLength(1));
    expect(_cart(tester).draft, isNull);
  });

  testWidgets('an unexpected error still stops the spinner', (tester) async {
    final world = await _open(tester);
    world.orders.throwOther = true;
    await _tapPlace(tester);
    expect(find.text(notSentMessage), findsOneWidget);
    expect(tester.widget<FilledButton>(_place).onPressed, isNotNull);
  });

  testWidgets('ASAP gone by the time of the tap: asks, sends nothing', (
    tester,
  ) async {
    var clock = DateTime.utc(2026, 12, 15, 12, 44); // 8:44 PM Manila
    final world = await _open(tester, clock: () => clock);
    expect(find.text('As soon as possible'), findsOneWidget);
    clock = DateTime.utc(2026, 12, 15, 12, 46);
    await _tapPlace(tester);
    expect(world.orders.calls, 0);
    expect(
      find.text("As soon as possible isn't available any more. Pick a time."),
      findsOneWidget,
    );
  });

  testWidgets('a time shown but never picked has passed: asks again', (
    tester,
  ) async {
    var clock = _now; // 1:07 PM Manila
    final world = await _open(tester, clock: () => clock);
    await tester.tap(find.text('Choose a time'));
    await tester.pumpAndSettle();
    expect(find.text('1:30 PM'), findsOneWidget);
    clock = DateTime.utc(2026, 12, 15, 5, 20); // 1:20 PM
    await _tapPlace(tester);
    expect(world.orders.calls, 0);
    expect(
      find.text('That time has passed; we picked the next one.'),
      findsOneWidget,
    );
    expect(find.text('1:45 PM'), findsOneWidget);
  });

  testWidgets('the chosen day stays chosen when today drops off the list', (
    tester,
  ) async {
    var clock = DateTime.utc(2026, 12, 15, 12, 10); // 8:10 PM Manila
    final world = await _open(tester, clock: () => clock);
    await tester.tap(find.text('Choose a time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomorrow').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('8:15 AM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('9:00 AM').last);
    await tester.pumpAndSettle();
    clock = DateTime.utc(2026, 12, 15, 12, 20); // 8:20 PM: today is gone
    await _tapPlace(tester);
    expect(world.orders.calls, 1);
    final pickup = world.orders.placed.values.single['pickup'] as Map;
    expect(pickup['asap'], isFalse);
    expect(pickup['at'], Timestamp.fromDate(DateTime.utc(2026, 12, 16, 1)));
  });

  testWidgets('a phone that arrives after login fills the empty field', (
    tester,
  ) async {
    final accounts = FakeAccountRepository.signedIn(phone: '');
    await _open(tester, accounts: accounts);
    expect(find.text('09171234567'), findsNothing);
    await accounts.updateDetails(phone: '09171234567');
    await tester.pumpAndSettle();
    expect(find.text('09171234567'), findsOneWidget);
  });

  testWidgets('hours the store changes while checkout is open are followed', (
    tester,
  ) async {
    final stores = StreamController<List<Store>>.broadcast();
    await _open(tester, stores: stores.stream);
    expect(find.text('As soon as possible'), findsOneWidget);
    stores.add([_store(hours: false)]);
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Drip & Co hasn't set its pickup hours yet, so it can't take orders in the app.",
      ),
      findsOneWidget,
    );
    await stores.close();
  });

  testWidgets("a menu that didn't load says so; Try again loads it", (
    tester,
  ) async {
    await _open(tester, menuFails: 1);
    expect(find.text(menuNotLoadedMessage), findsOneWidget);
    expect(tester.widget<FilledButton>(_place).onPressed, isNull);
    await tester.tap(find.widgetWithText(TextButton, 'Try again'));
    await tester.pumpAndSettle();
    expect(find.text(menuNotLoadedMessage), findsNothing);
    expect(tester.widget<FilledButton>(_place).onPressed, isNotNull);
  });

  testWidgets('a phone the customer typed is kept', (tester) async {
    final accounts = FakeAccountRepository.signedIn(phone: '');
    await _open(tester, accounts: accounts);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Phone'),
      '09181112222',
    );
    await accounts.updateDetails(phone: '09171234567');
    await tester.pumpAndSettle();
    expect(find.text('09181112222'), findsOneWidget);
  });
}
