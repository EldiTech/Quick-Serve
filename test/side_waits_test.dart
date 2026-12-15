import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/store_side/menu_switches.dart';
import 'package:quickserve/store_side/orders_board.dart';
import 'package:quickserve/store_side/store_order_screen.dart';
import 'package:quickserve/store_side/store_settings.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/widgets/placeholders.dart';
import 'package:quickserve/widgets/plate_loader.dart';

import 'support/fake_orders.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

/// [home] on a tall screen, with Drip & Co, its menu, its QR and order o1;
/// nothing has arrived yet on the first frame.
Future<void> _open(WidgetTester tester, Widget home) async {
  await tester.binding.setSurfaceSize(const Size(500, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    testApp(
      home: home,
      orders: FakeOrderRepository()..put('o1', sampleOrder()),
      stores: FakeStoreRepository(
        stores: [sampleStore()],
        menus: {
          'drip-and-co': const [
            Product(
              id: 'latte',
              name: 'Iced Latte',
              price: 98,
              section: 'Coffee',
              order: 1,
            ),
          ],
        },
        images: {'drip-and-co/qr1': tinyJpeg()},
      ),
    ),
  );
}

void main() {
  testWidgets('the board while loading: the same line over placeholder rows', (
    tester,
  ) async {
    await _open(
      tester,
      const Scaffold(body: OrdersBoard(storeId: 'drip-and-co')),
    );
    expect(find.text('Loading orders…'), findsOneWidget);
    expect(find.byType(OrderRowsSkeleton), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(OrderRowsSkeleton), findsNothing);
  });

  testWidgets('the menu while loading: the same line over switch rows', (
    tester,
  ) async {
    await _open(
      tester,
      const Scaffold(body: MenuSwitches(storeId: 'drip-and-co')),
    );
    expect(find.text('Loading the menu…'), findsOneWidget);
    expect(find.byType(SwitchRowsSkeleton), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(SwitchRowsSkeleton), findsNothing);
  });

  testWidgets('one order while loading: the plate and the same line', (
    tester,
  ) async {
    await _open(tester, const StoreOrderScreen(orderId: 'o1'));
    expect(find.byType(PlateLoader), findsOneWidget);
    expect(find.text('Loading the order…'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(PlateLoader), findsNothing);
  });

  testWidgets('settings while loading: the plate and the same line, then a '
      'QR-shaped placeholder while the QR loads', (tester) async {
    await _open(
      tester,
      const Scaffold(body: StoreSettings(storeId: 'drip-and-co')),
    );
    expect(find.byType(PlateLoader), findsOneWidget);
    expect(find.text('Loading your store…'), findsOneWidget);

    for (var i = 0; i < 3 && find.text('Loading QR…').evaluate().isEmpty; i++) {
      await tester.pump();
    }
    expect(find.byType(PlateLoader), findsNothing);
    expect(find.text('Loading QR…'), findsOneWidget);
    expect(find.byType(QrSkeleton), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.byType(QrSkeleton), findsNothing);
  });
}
