import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/notify/push_service.dart';
import 'package:quickserve/order/cart.dart';
import 'package:quickserve/order/checkout_screen.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/orders/order_track_screen.dart';
import 'package:quickserve/shell/app_shell.dart';
import 'package:quickserve/store_side/store_order_screen.dart';
import 'package:quickserve/store_side/store_side_screen.dart';
import 'package:quickserve/stores/product_data.dart';

import 'support/fake_accounts.dart';
import 'support/fake_orders.dart';
import 'support/fake_push.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

const _offLine =
    'Notifications are off, so new orders only ring while this screen is open.';

FakeStoreRepository _stores() => FakeStoreRepository(
  stores: [sampleStore()],
  menus: {
    'drip-and-co': const [
      Product(id: 'latte', name: 'Iced Latte', price: 98),
      Product(id: 'rice', name: 'Chicken Rice', price: 88),
    ],
  },
);

Future<void> _openStoreScreen(WidgetTester tester, PushService push) async {
  await tester.binding.setSurfaceSize(const Size(500, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    testApp(
      home: const StoreSideScreen(storeId: 'drip-and-co'),
      push: push,
      stores: _stores(),
      orders: FakeOrderRepository(),
    ),
  );
  await tester.pumpAndSettle();
}

/// The phone going to the background and coming back.
Future<void> _background(WidgetTester tester) async {
  for (final s in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  await tester.pump();
}

Future<void> _foreground(WidgetTester tester) async {
  for (final s in [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  await tester.pumpAndSettle();
}

/// The checkout for Drip & Co with two items in the cart, signed in as Ana.
Future<void> _openCheckout(
  WidgetTester tester,
  PushService push, {
  FakeOrderRepository? orders,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 2600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    testApp(
      home: CheckoutScreen(store: sampleStore()),
      push: push,
      orders: orders,
      accounts: FakeAccountRepository.signedIn(phone: '09171234567'),
      stores: _stores(),
      cart: MemoryCartStorage()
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
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _placeOrder(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Place order · ₱186'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('placing an order asks for notifications once', (tester) async {
    final push = FakePushService(
      permissionNow: PushPermission.notAsked,
      answerToAsk: PushPermission.granted,
    );
    await _openCheckout(tester, push);
    expect(push.asks, 0);
    await _placeOrder(tester);
    expect(find.byType(OrderTrackScreen), findsOneWidget);
    expect(push.asks, 1);

    // A second order, on a fresh screen: the question was answered, so the
    // screen doesn't put it again.
    await tester.pumpWidget(const SizedBox());
    await _openCheckout(tester, push);
    await _placeOrder(tester);
    expect(find.byType(OrderTrackScreen), findsOneWidget);
    expect(push.asks, 1);
  });

  testWidgets('a failed order asks nothing', (tester) async {
    final push = FakePushService(permissionNow: PushPermission.notAsked);
    await _openCheckout(
      tester,
      push,
      orders: FakeOrderRepository()..failNext = 1,
    );
    await _placeOrder(tester);
    expect(find.byType(OrderTrackScreen), findsNothing);
    expect(push.asks, 0);
  });

  testWidgets('opening the store screen asks', (tester) async {
    final push = FakePushService(permissionNow: PushPermission.notAsked);
    await _openStoreScreen(tester, push);
    expect(push.asks, 1);
  });

  testWidgets('store screen shows the off line when denied, with Turn on', (
    tester,
  ) async {
    final push = FakePushService(permissionNow: PushPermission.denied);
    await _openStoreScreen(tester, push);
    expect(find.text(_offLine), findsOneWidget);
    final turnOn = find.widgetWithText(TextButton, 'Turn on');
    expect(tester.getSize(turnOn).height, greaterThanOrEqualTo(48));
    await tester.tap(turnOn);
    await tester.pump();
    expect(push.settingsOpened, 1);
  });

  testWidgets('the off line goes away once it is switched on in Settings', (
    tester,
  ) async {
    final push = FakePushService(permissionNow: PushPermission.denied);
    await _openStoreScreen(tester, push);
    expect(find.text(_offLine), findsOneWidget);
    await _background(tester);
    push.permissionNow = PushPermission.granted;
    await _foreground(tester);
    expect(find.text(_offLine), findsNothing);
  });

  testWidgets('no off line when granted', (tester) async {
    await _openStoreScreen(tester, FakePushService());
    expect(find.text(_offLine), findsNothing);
    expect(find.text('Turn on'), findsNothing);
  });

  testWidgets('store screen marks its store on screen, and clears it when '
      'left or backgrounded', (tester) async {
    final push = FakePushService();
    await tester.pumpWidget(
      testApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const StoreSideScreen(storeId: 'drip-and-co'),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
        push: push,
        stores: _stores(),
      ),
    );
    expect(push.onScreen.storeId, isNull);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(push.onScreen.storeId, 'drip-and-co');

    await _background(tester);
    expect(push.onScreen.storeId, isNull);
    await _foreground(tester);
    expect(push.onScreen.storeId, 'drip-and-co');

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pop();
    await tester.pumpAndSettle();
    expect(push.onScreen.storeId, isNull);
  });

  testWidgets('order screen marks its order on screen, and clears it when '
      'left', (tester) async {
    final push = FakePushService();
    final orders = FakeOrderRepository()..put('o1', sampleOrder());
    await tester.pumpWidget(
      testApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const OrderTrackScreen(orderId: 'o1'),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
        push: push,
        orders: orders,
        stores: _stores(),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(push.onScreen.orderId, 'o1');

    await _background(tester);
    expect(push.onScreen.orderId, isNull);
    await _foreground(tester);
    expect(push.onScreen.orderId, 'o1');

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(push.onScreen.orderId, isNull);
  });

  testWidgets('leaving a screen leaves what another screen set', (
    tester,
  ) async {
    final push = FakePushService();
    await _openStoreScreen(tester, push);
    push.onScreen.storeId = 'another-store';
    await tester.pumpWidget(const SizedBox());
    expect(push.onScreen.storeId, 'another-store');
  });

  group('a tapped notification', () {
    Future<FakePushService> openShell(WidgetTester tester) async {
      final push = FakePushService();
      await tester.pumpWidget(
        testApp(
          home: const AppShell(),
          push: push,
          orders: FakeOrderRepository()..put('o1', sampleOrder()),
          stores: _stores(),
        ),
      );
      await tester.pumpAndSettle();
      return push;
    }

    testWidgets('starts push once, with the app\'s accounts', (tester) async {
      final push = await openShell(tester);
      expect(push.starts, 1);
      expect(push.startedWith, isNotNull);
    });

    testWidgets('a customer tap opens the order screen', (tester) async {
      final push = await openShell(tester);
      push.tap(
        const PushTap(orderId: 'o1', storeId: 'drip-and-co', side: 'customer'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(OrderTrackScreen), findsOneWidget);
      expect(
        tester.widget<OrderTrackScreen>(find.byType(OrderTrackScreen)).orderId,
        'o1',
      );
    });

    testWidgets('a store tap opens the store order screen', (tester) async {
      final push = await openShell(tester);
      push.tap(
        const PushTap(orderId: 'o1', storeId: 'drip-and-co', side: 'store'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(StoreOrderScreen), findsOneWidget);
      expect(
        tester.widget<StoreOrderScreen>(find.byType(StoreOrderScreen)).orderId,
        'o1',
      );
    });
  });

  testWidgets('everything works with NoPushService (nothing asked, no line)', (
    tester,
  ) async {
    await _openStoreScreen(tester, const NoPushService());
    expect(find.text(_offLine), findsNothing);
    expect(find.text('Turn on'), findsNothing);
    expect(find.text('Orders'), findsWidgets);

    await tester.pumpWidget(
      testApp(home: const AppShell(), push: const NoPushService()),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
  });
}
