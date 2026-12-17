import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/order/cart.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/order/order_record.dart';
import 'package:quickserve/orders/active_order_cards.dart';
import 'package:quickserve/orders/order_track_screen.dart';
import 'package:quickserve/shell/app_shell.dart';

import 'support/fake_accounts.dart';
import 'support/fake_orders.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

/// Tue 15 Dec 2026, 10:00 AM in Manila.
final _now = DateTime.utc(2026, 12, 15, 2);

/// Home, signed in as user1abc unless [accounts] says otherwise.
Future<void> _open(
  WidgetTester tester,
  FakeOrderRepository orders, {
  FakeAccountRepository? accounts,
  CartStorage? cart,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    testApp(
      home: const AppShell(),
      accounts: accounts ?? FakeAccountRepository.signedIn(),
      orders: orders,
      stores: FakeStoreRepository(stores: [sampleStore()]),
      cart: cart,
      now: _now,
    ),
  );
  await tester.pumpAndSettle();
}

FakeOrderRepository _preparing() => FakeOrderRepository()
  ..put(
    'order1',
    sampleOrder(
      status: 'preparing',
      payment: {'state': 'received'},
      pickupAt: DateTime.utc(2026, 12, 15, 6, 30),
    ),
  );

void main() {
  testWidgets('a current order has a card that opens it', (tester) async {
    await _open(tester, _preparing());
    expect(find.byType(ActiveOrderCards), findsOneWidget);
    expect(find.text('C614 · Drip & Co'), findsOneWidget);
    expect(find.text('Preparing · 2:30 PM'), findsOneWidget);

    await tester.tap(find.text('C614 · Drip & Co'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderTrackScreen), findsOneWidget);
    expect(find.text('Drip & Co is preparing your order'), findsOneWidget);
  });

  testWidgets('an order declined in the last 24 hours shows; older ones '
      "don't", (tester) async {
    await _open(
      tester,
      FakeOrderRepository()
        ..put(
          'o23',
          sampleOrder(
            status: 'declined',
            reason: 'Out of milk',
            updatedAt: _now.subtract(const Duration(hours: 23)),
          ),
        )
        ..put(
          'o25',
          sampleOrder(
            status: 'declined',
            reason: 'Closed early',
            updatedAt: _now.subtract(const Duration(hours: 25)),
          ),
        )
        ..put('done', sampleOrder(status: 'pickedUp')),
    );
    expect(find.text('${pickupCode('o23')} · Drip & Co'), findsOneWidget);
    expect(find.text('Declined · 2:30 PM'), findsOneWidget);
    expect(find.text('${pickupCode('o25')} · Drip & Co'), findsNothing);
    expect(find.text('${pickupCode('done')} · Drip & Co'), findsNothing);
  });

  testWidgets('the soonest pickup comes first', (tester) async {
    await _open(
      tester,
      FakeOrderRepository()
        ..put('late', sampleOrder(pickupAt: DateTime.utc(2026, 12, 15, 9)))
        ..put('soon', sampleOrder(pickupAt: DateTime.utc(2026, 12, 15, 4))),
    );
    expect(
      tester.getTopLeft(find.text('${pickupCode('soon')} · Drip & Co')).dy,
      lessThan(
        tester.getTopLeft(find.text('${pickupCode('late')} · Drip & Co')).dy,
      ),
    );
  });

  testWidgets('a guest sees no order cards', (tester) async {
    await _open(tester, _preparing(), accounts: FakeAccountRepository());
    expect(find.text('C614 · Drip & Co'), findsNothing);
    expect(find.text('Hello, guest!'), findsOneWidget);
  });

  testWidgets('the order being built is still there, below', (tester) async {
    final cart = MemoryCartStorage()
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
          ],
        ).toJson(),
      );
    await _open(tester, _preparing(), cart: cart);
    final building = find.text('You have an order from Drip & Co');
    expect(building, findsOneWidget);
    expect(
      tester.getTopLeft(find.text('C614 · Drip & Co')).dy,
      lessThan(tester.getTopLeft(building).dy),
    );
  });

  testWidgets('an order with a message from the store shows 1 new message', (
    tester,
  ) async {
    await _open(
      tester,
      FakeOrderRepository()..put(
        'order1',
        sampleOrder(
          status: 'preparing',
          payment: {'state': 'received'},
          chat: {'count': 1, 'customerUnread': 1},
        ),
      ),
    );
    expect(find.text('1 new message'), findsOneWidget);
  });
}
