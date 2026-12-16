import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/about/about_screen.dart';
import 'package:quickserve/home/home_screen.dart';
import 'package:quickserve/orders/orders_tab.dart';
import 'package:quickserve/store_side/orders_board.dart';
import 'package:quickserve/stores/stores_screen.dart';
import 'package:quickserve/theme/transitions.dart';
import 'package:quickserve/widgets/page_parts.dart';
import 'package:quickserve/widgets/placeholders.dart';

import 'support/fake_accounts.dart';
import 'support/fake_orders.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

/// [screen] in a page, signed in as user1abc, with Drip & Co and order o1
/// unless told otherwise, once it has settled.
Future<void> _show(
  WidgetTester tester,
  Widget screen, {
  FakeOrderRepository? orders,
  FakeStoreRepository? stores,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    testApp(
      home: Scaffold(body: screen),
      accounts: FakeAccountRepository.signedIn(),
      orders: orders ?? (FakeOrderRepository()..put('o1', sampleOrder())),
      stores: stores ?? FakeStoreRepository(stores: [sampleStore()]),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('short lists show a faint fork behind them', (tester) async {
    for (final screen in const [
      StoresScreen(),
      OrdersTab(),
      AboutScreen(),
      OrdersBoard(storeId: 'drip-and-co'),
    ]) {
      await _show(tester, screen);
      expect(
        find.byType(ForkWatermark),
        findsOneWidget,
        reason: '${screen.runtimeType}',
      );
    }
  });

  testWidgets(
    'Home, the empty Orders page and the loading Stores page have no fork',
    (tester) async {
      await _show(tester, const HomeScreen());
      expect(find.byType(ForkWatermark), findsNothing, reason: 'Home');

      await _show(tester, const OrdersTab(), orders: FakeOrderRepository());
      expect(
        find.text('No orders yet. Your orders will show here.'),
        findsOneWidget,
      );
      expect(find.byType(ForkWatermark), findsNothing, reason: 'no orders');

      final held = HeldStoreRepository();
      addTearDown(held.stores.close);
      addTearDown(held.menu.close);
      await tester.binding.setSurfaceSize(const Size(500, 1200));
      await tester.pumpWidget(
        testApp(
          home: const Scaffold(body: StoresScreen()),
          stores: held,
        ),
      );
      await tester.pump(BrandMotion.placeholderDelay * 2);
      expect(find.byType(StoresPageSkeleton), findsOneWidget);
      expect(find.byType(ForkWatermark), findsNothing, reason: 'loading');
    },
  );
}
