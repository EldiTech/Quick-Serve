import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/order/order_record.dart';
import 'package:quickserve/orders/order_row.dart';
import 'package:quickserve/orders/order_track_screen.dart';
import 'package:quickserve/shell/app_shell.dart';
import 'package:quickserve/stores/stores_screen.dart';

import 'support/fake_accounts.dart';
import 'support/fake_orders.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

/// The Orders tab, signed in as user1abc, at Tue 15 Dec 2026, 10:00 AM in
/// Manila.
Future<void> _open(WidgetTester tester, FakeOrderRepository orders) async {
  await tester.binding.setSurfaceSize(const Size(500, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    testApp(
      home: const AppShell(initialTab: AppTab.orders),
      accounts: FakeAccountRepository.signedIn(),
      orders: orders,
      stores: FakeStoreRepository(stores: [sampleStore()]),
    ),
  );
  await tester.pumpAndSettle();
}

/// Two current orders (3:00 PM and 1:00 PM today) and three past ones.
FakeOrderRepository _five() => FakeOrderRepository()
  ..put('o1', sampleOrder(pickupAt: DateTime.utc(2026, 12, 15, 7)))
  ..put(
    'o2',
    sampleOrder(
      status: 'preparing',
      payment: {'state': 'received'},
      pickupAt: DateTime.utc(2026, 12, 15, 5),
    ),
  )
  ..put(
    'o3',
    sampleOrder(
      status: 'pickedUp',
      payment: {'state': 'received'},
      createdAt: DateTime.utc(2026, 12, 14, 1),
    ),
  )
  ..put(
    'o4',
    sampleOrder(status: 'cancelled', createdAt: DateTime.utc(2026, 12, 13)),
  )
  ..put(
    'o5',
    sampleOrder(
      status: 'declined',
      reason: 'Out of milk',
      createdAt: DateTime.utc(2026, 12, 14, 3),
    ),
  );

/// The ids of the orders listed, top to bottom.
List<String> _shown(WidgetTester tester) => [
  for (final r in tester.widgetList<OrderRow>(find.byType(OrderRow)))
    r.order.id,
];

Finder _row(String id) =>
    find.byWidgetPredicate((w) => w is OrderRow && w.order.id == id);

void main() {
  testWidgets('Current shows first, soonest pickup first; Past is newest '
      'first', (tester) async {
    await _open(tester, _five());
    expect(find.text('Current · 2'), findsOneWidget);
    expect(find.text('Past · 3'), findsOneWidget);
    expect(_shown(tester), ['o2', 'o1']);

    await tester.tap(find.text('Past · 3'));
    await tester.pumpAndSettle();
    expect(_shown(tester), ['o5', 'o3', 'o4']);

    await tester.tap(find.text('Current · 2'));
    await tester.pumpAndSettle();
    expect(_shown(tester), ['o2', 'o1']);
  });

  testWidgets('only past orders: opens on Past; Current says nothing is on '
      'the way and offers the stores', (tester) async {
    await _open(
      tester,
      FakeOrderRepository()..put(
        'o3',
        sampleOrder(status: 'pickedUp', payment: {'state': 'received'}),
      ),
    );
    expect(find.text('Current'), findsOneWidget);
    expect(_shown(tester), ['o3']);

    await tester.tap(find.text('Current'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderRow), findsNothing);
    expect(find.text('Nothing on the way right now.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Browse stores'));
    await tester.pumpAndSettle();
    expect(find.byType(StoresScreen), findsOneWidget);
  });

  testWidgets('only current orders: Past says there are none yet', (
    tester,
  ) async {
    await _open(tester, FakeOrderRepository()..put('o1', sampleOrder()));
    await tester.tap(find.text('Past'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderRow), findsNothing);
    expect(find.text('No past orders yet.'), findsOneWidget);
  });

  testWidgets('a row shows the code, store, items, pickup and status; '
      'tapping it opens the order', (tester) async {
    await _open(tester, _five());
    final row = _row('o2');
    Finder inRow(String text) =>
        find.descendant(of: row, matching: find.text(text));
    expect(inRow('${pickupCode('o2')} · Drip & Co'), findsOneWidget);
    expect(inRow('2 items · ₱186'), findsOneWidget);
    expect(inRow('1:00 PM'), findsOneWidget);
    expect(inRow('Preparing'), findsOneWidget);

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(OrderTrackScreen), findsOneWidget);
    expect(find.text('Drip & Co is preparing your order'), findsOneWidget);
  });

  testWidgets('no orders: says so, and Browse stores opens Stores', (
    tester,
  ) async {
    await _open(tester, FakeOrderRepository());
    expect(
      find.text('No orders yet. Your orders will show here.'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Browse stores'));
    await tester.pumpAndSettle();
    expect(find.byType(StoresScreen), findsOneWidget);
  });

  testWidgets('a part-1 order shows Waiting for payment', (tester) async {
    await _open(
      tester,
      FakeOrderRepository()..put('o1', sampleOrder(payment: null)),
    );
    expect(
      find.descendant(
        of: _row('o1'),
        matching: find.text('Waiting for payment'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a load error offers Try again', (tester) async {
    final orders = _five()..failWatch = true;
    await _open(tester, orders);
    expect(
      find.text("Couldn't load your orders. Check your connection."),
      findsOneWidget,
    );
    expect(find.byType(OrderRow), findsNothing);

    orders.failWatch = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(_shown(tester), ['o2', 'o1']);
  });

  testWidgets("someone else's orders aren't listed", (tester) async {
    await _open(
      tester,
      FakeOrderRepository()
        ..put('o1', sampleOrder())
        ..put('o2', sampleOrder(uid: 'someone-else')),
    );
    expect(find.byType(OrderRow), findsOneWidget);
    expect(_row('o1'), findsOneWidget);
  });

  testWidgets('a row shows how many new messages', (tester) async {
    await _open(
      tester,
      FakeOrderRepository()..put(
        'o1',
        sampleOrder(
          status: 'preparing',
          payment: {'state': 'received'},
          chat: {'count': 3, 'customerUnread': 3},
        ),
      ),
    );
    expect(find.text('3 new messages'), findsOneWidget);
  });
}
