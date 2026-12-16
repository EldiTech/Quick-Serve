import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/order/order_record.dart';
import 'package:quickserve/store_side/store_side_screen.dart';
import 'package:quickserve/widgets/micro_motion.dart';

import 'support/fake_orders.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

/// Drip & Co's board with two new orders, o1 and o2, open and still.
Future<FakeOrderRepository> _openBoard(
  WidgetTester tester, {
  bool reduceMotion = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final orders = FakeOrderRepository()
    ..put('o1', sampleOrder())
    ..put('o2', sampleOrder());
  await tester.pumpWidget(
    testApp(
      home: const StoreSideScreen(storeId: 'drip-and-co'),
      orders: orders,
      stores: FakeStoreRepository(stores: [sampleStore()]),
      reduceMotion: reduceMotion,
    ),
  );
  await tester.pumpAndSettle();
  return orders;
}

/// Order [id] reaches the board as [order]. The watch hands it over on
/// the first frame and the board shows it on the second.
Future<void> _arrive(
  WidgetTester tester,
  FakeOrderRepository orders,
  String id,
  Map<String, dynamic> order,
) async {
  orders.put(id, order);
  await tester.pump();
  await tester.pump();
}

Finder get _glowing =>
    find.byWidgetPredicate((w) => w is ArrivalGlow && w.play);

/// Order [id]'s row on the board: "P034 · Ana Santos".
Finder _row(String id) => find.text('${pickupCode(id)} · Ana Santos');

void main() {
  testWidgets('orders already there when the board opens do not glow', (
    tester,
  ) async {
    await _openBoard(tester);
    expect(_row('o1'), findsOneWidget);
    expect(_row('o2'), findsOneWidget);
    expect(find.byType(ArrivalGlow), findsNWidgets(2));
    expect(_glowing, findsNothing);
  });

  testWidgets('a new order glows once', (tester) async {
    final orders = await _openBoard(tester);
    await _arrive(tester, orders, 'o3', sampleOrder());
    expect(_glowing, findsOneWidget);
    expect(find.ancestor(of: _row('o3'), matching: _glowing), findsOneWidget);
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a rebuild does not glow again', (tester) async {
    final orders = await _openBoard(tester);
    await _arrive(tester, orders, 'o3', sampleOrder());
    await tester.pumpAndSettle();

    final search = find.byType(TextField);
    await tester.enterText(search, 'P');
    await tester.pump();
    await tester.enterText(search, '');
    await tester.pump();
    expect(_row('o3'), findsOneWidget);
    expect(_glowing, findsNothing);
  });

  testWidgets('an order moving to another column does not glow', (
    tester,
  ) async {
    final orders = await _openBoard(tester);
    await _arrive(tester, orders, 'o1', sampleOrder(status: 'confirmed'));
    expect(find.text('To prepare'), findsOneWidget);
    expect(_row('o1'), findsOneWidget);
    expect(_glowing, findsNothing);
    // Nor does the row that stayed put light up again as the board redraws.
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('reduce motion: no glow', (tester) async {
    final orders = await _openBoard(tester, reduceMotion: true);
    await _arrive(tester, orders, 'o3', sampleOrder());
    expect(_row('o3'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('scrolling a new order away and back does not glow it again', (
    tester,
  ) async {
    // A short screen and a long Done list, so the New section leaves the
    // list's reach when scrolled to the bottom.
    await tester.binding.setSurfaceSize(const Size(500, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final orders = FakeOrderRepository();
    for (var i = 0; i < 12; i++) {
      orders.put(
        'done$i',
        sampleOrder(
          status: 'pickedUp',
          payment: {'state': 'received'},
          updatedAt: DateTime.utc(2026, 12, 15, 1, i),
        ),
      );
    }
    await tester.pumpWidget(
      testApp(
        home: const StoreSideScreen(storeId: 'drip-and-co'),
        orders: orders,
        stores: FakeStoreRepository(stores: [sampleStore()]),
      ),
    );
    await tester.pumpAndSettle();
    await _arrive(tester, orders, 'o3', sampleOrder());
    expect(_glowing, findsOneWidget);
    await tester.pumpAndSettle();

    final list = find.byType(ListView).first;
    await tester.drag(list, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(_row('o3'), findsNothing, reason: 'its section left the list');
    await tester.drag(list, const Offset(0, 3000));
    await tester.pump();
    expect(_row('o3'), findsOneWidget);
    expect(_glowing, findsNothing);
  });
}
