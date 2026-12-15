import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/orders/order_track_screen.dart';
import 'package:quickserve/shell/app_shell.dart';
import 'package:quickserve/widgets/placeholders.dart';
import 'package:quickserve/widgets/plate_loader.dart';

import 'support/fake_accounts.dart';
import 'support/fake_orders.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

/// A tall screen, so the whole page is built.
Future<void> _tall(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(500, 2600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

/// The order o1 (waiting for its GCash payment) on its screen; nothing has
/// arrived yet on the first frame.
Future<void> _openOrder(WidgetTester tester) async {
  await _tall(tester);
  await tester.pumpWidget(
    testApp(
      home: const OrderTrackScreen(orderId: 'o1'),
      orders: FakeOrderRepository()..put('o1', sampleOrder()),
      stores: FakeStoreRepository(
        stores: [sampleStore()],
        images: {'drip-and-co/qr1': tinyJpeg()},
      ),
    ),
  );
}

final _qrImage = find.byWidgetPredicate(
  (w) => w is Image && w.semanticLabel == 'GCash QR code for Drip & Co',
);

void main() {
  testWidgets('Orders tab while loading: the same line over placeholder rows', (
    tester,
  ) async {
    await _tall(tester);
    await tester.pumpWidget(
      testApp(
        home: const AppShell(initialTab: AppTab.orders),
        accounts: FakeAccountRepository.signedIn(),
        orders: FakeOrderRepository()..put('o1', sampleOrder()),
        stores: FakeStoreRepository(stores: [sampleStore()]),
      ),
    );
    expect(find.text('Loading your orders…'), findsOneWidget);
    expect(find.byType(OrderRowsSkeleton), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.byType(OrderRowsSkeleton), findsNothing);
  });

  testWidgets('order tracking while loading: the plate and the same line', (
    tester,
  ) async {
    await _openOrder(tester);
    expect(find.byType(PlateLoader), findsOneWidget);
    expect(find.text('Loading your order…'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.byType(PlateLoader), findsNothing);
  });

  testWidgets(
    'pay card while the QR loads: a QR-shaped placeholder and the same words',
    (tester) async {
      await _openOrder(tester);
      for (var i = 0; i < 3 && find.text('Loading QR…').evaluate().isEmpty; i++) {
        await tester.pump();
      }
      expect(find.text('Loading QR…'), findsOneWidget);
      expect(find.byType(QrSkeleton), findsOneWidget);

      await tester.pumpAndSettle();
      expect(_qrImage, findsOneWidget);
      expect(find.byType(QrSkeleton), findsNothing);
    },
  );
}
