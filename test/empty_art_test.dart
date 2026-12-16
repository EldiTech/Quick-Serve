import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/store_side/menu_switches.dart';
import 'package:quickserve/store_side/store_side_screen.dart';
import 'package:quickserve/stores/store_screen.dart';
import 'package:quickserve/widgets/counter_bell_art.dart';
import 'package:quickserve/widgets/storefront_art.dart';

import 'support/fake_orders.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

const _noOrders =
    'No orders right now. New orders ring while this screen is open.';

/// Drip & Co's store screen, on its Orders tab.
Future<void> _openBoard(
  WidgetTester tester,
  FakeOrderRepository orders, {
  Size surface = const Size(500, 2400),
}) async {
  await tester.binding.setSurfaceSize(surface);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    testApp(
      home: const StoreSideScreen(storeId: 'drip-and-co'),
      orders: orders,
      stores: FakeStoreRepository(stores: [sampleStore()]),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'empty board: the counter drawing above the same line, then it rests',
    (tester) async {
      await _openBoard(tester, FakeOrderRepository());
      expect(find.byType(CounterBellArt), findsOneWidget);
      expect(find.text(_noOrders), findsOneWidget);
      expect(
        tester.getRect(find.byType(CounterBellArt)).bottom,
        lessThan(tester.getRect(find.text(_noOrders)).top),
      );
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  testWidgets('search with no match: the plain line, no drawing', (
    tester,
  ) async {
    await _openBoard(tester, FakeOrderRepository()..put('o1', sampleOrder()));
    await tester.enterText(find.byType(TextField), 'ZZZ');
    await tester.pump();
    expect(find.text('No orders with that code.'), findsOneWidget);
    expect(find.byType(CounterBellArt), findsNothing);
  });

  testWidgets('empty menus show the small storefront', (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      testApp(
        home: const Scaffold(body: MenuSwitches(storeId: 'drip-and-co')),
        stores: FakeStoreRepository(stores: [sampleStore()]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SimpleStorefrontArt), findsOneWidget);
    expect(find.text('No items on the menu yet.'), findsOneWidget);

    await tester.pumpWidget(
      testApp(
        home: StoreScreen(store: sampleStore()),
        stores: FakeStoreRepository(stores: [sampleStore()]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SimpleStorefrontArt), findsOneWidget);
    expect(find.text('No products yet.'), findsOneWidget);
  });

  testWidgets('large text (2.0) on a 360×640 screen: the empty board fits', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openBoard(
      tester,
      FakeOrderRepository(),
      surface: const Size(360, 640),
    );
    expect(find.byType(CounterBellArt), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
