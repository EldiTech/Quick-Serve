import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/chat/order_chat_screen.dart';
import 'package:quickserve/order/chat_message.dart';
import 'package:quickserve/order/order_record.dart';
import 'package:quickserve/order/order_repository.dart';
import 'package:quickserve/store_side/store_side_screen.dart';

import 'support/fake_device.dart';
import 'support/fake_orders.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

/// 9:00 AM, Tue 15 Dec 2026, in Manila.
final _nineAm = DateTime.utc(2026, 12, 15, 1, 0);

/// Drip & Co's store screen, on its Orders tab, with the clock at [now]
/// (default Tue 15 Dec 2026, 10:00 AM in Manila).
Widget _storeScreen(
  FakeOrderRepository orders, {
  FakeDeviceServices? device,
  DateTime? now,
}) => testApp(
  home: const StoreSideScreen(storeId: 'drip-and-co'),
  orders: orders,
  device: device,
  now: now,
  stores: FakeStoreRepository(stores: [sampleStore()]),
);

Future<void> _openBoard(
  WidgetTester tester,
  FakeOrderRepository orders, {
  FakeDeviceServices? device,
  DateTime? now,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(_storeScreen(orders, device: device, now: now));
  await tester.pumpAndSettle();
}

/// Order [id]'s card on the board: "P034 · Ana Santos".
Finder _card(String id) => find.text('${pickupCode(id)} · Ana Santos');

/// A section heading on the board, as screen readers find it.
Finder _heading(String text) => find.ancestor(
  of: find.text(text),
  matching: find.byWidgetPredicate(
    (w) => w is Semantics && (w.properties.header ?? false),
  ),
);

/// A button by its words, whatever its kind.
Finder _button(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
);

Future<void> _press(WidgetTester tester, String label) async {
  final button = _button(label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _openOrder(WidgetTester tester, String id) async {
  await tester.tap(_card(id));
  await tester.pumpAndSettle();
}

/// Sent this morning, with its receipt waiting to be checked.
Map<String, dynamic> _checking({String? ref = '1234567890123'}) => sampleOrder(
  payment: {'state': 'checking', 'ref': ?ref},
  updatedAt: _nineAm,
);

/// Paid, and at [status], with the chat counts in [chat].
Map<String, dynamic> _paid(
  String status, {
  DateTime? updatedAt,
  Map<String, Object?>? chat,
}) => sampleOrder(
  status: status,
  payment: const {'state': 'received'},
  updatedAt: updatedAt,
  chat: chat,
);

String? _status(FakeOrderRepository orders, String id) =>
    orders.placed[id]!['status'] as String?;

Map<Object?, Object?> _payment(FakeOrderRepository orders, String id) =>
    orders.placed[id]!['payment'] as Map<Object?, Object?>;

void main() {
  group('The board', () {
    testWidgets('sections and order', (tester) async {
      final orders = FakeOrderRepository()
        ..put(
          'new-late',
          sampleOrder(pickupAt: DateTime.utc(2026, 12, 15, 7, 0)),
        )
        ..put(
          'new-soon',
          sampleOrder(pickupAt: DateTime.utc(2026, 12, 15, 4, 0)),
        )
        ..put('to-prepare', _paid('confirmed'))
        ..put('preparing', _paid('preparing'))
        ..put('ready', _paid('ready'))
        ..put(
          'picked-up',
          _paid('pickedUp', updatedAt: DateTime.utc(2026, 12, 15, 0, 30)),
        )
        ..put(
          'declined',
          sampleOrder(
            status: 'declined',
            reason: 'Too busy',
            updatedAt: DateTime.utc(2026, 12, 15, 1, 30),
          ),
        )
        ..put(
          'cancelled',
          sampleOrder(status: 'cancelled', updatedAt: _nineAm),
        );
      await _openBoard(tester, orders);

      // Top to bottom: each heading, then its cards in order.
      final sequence = [
        _heading('New'),
        _card('new-soon'),
        _card('new-late'),
        _heading('To prepare'),
        _card('to-prepare'),
        _heading('Preparing'),
        _card('preparing'),
        _heading('Ready'),
        _card('ready'),
        _heading('Done today'),
        _card('declined'),
        _card('cancelled'),
        _card('picked-up'),
      ];
      for (final part in sequence) {
        expect(part, findsOneWidget);
      }
      for (var i = 1; i < sequence.length; i++) {
        expect(
          tester.getTopLeft(sequence[i - 1]).dy,
          lessThan(tester.getTopLeft(sequence[i]).dy),
          reason: '${sequence[i - 1]} should be above ${sequence[i]}',
        );
      }
      expect(find.text('2 items · ₱186'), findsNWidgets(8));
      expect(find.text('Check payment'), findsNothing);
      expect(find.text('Waiting for payment'), findsNWidgets(2));
    });

    testWidgets('Done today starts at Manila midnight', (tester) async {
      final orders = FakeOrderRepository()
        // Mon 11:50 PM and Tue 12:10 AM in Manila.
        ..put(
          'o1',
          _paid('pickedUp', updatedAt: DateTime.utc(2026, 12, 14, 15, 50)),
        )
        ..put(
          'o2',
          _paid('pickedUp', updatedAt: DateTime.utc(2026, 12, 14, 16, 10)),
        );
      // Tue 12:30 AM in Manila.
      await _openBoard(tester, orders, now: DateTime.utc(2026, 12, 14, 16, 30));

      expect(_card('o1'), findsNothing);
      expect(_card('o2'), findsOneWidget);
    });

    testWidgets('the board rolls over at midnight while it is open', (
      tester,
    ) async {
      final device = FakeDeviceServices();
      final orders = FakeOrderRepository()
        // Picked up Mon 11:40 PM in Manila.
        ..put(
          'o1',
          _paid('pickedUp', updatedAt: DateTime.utc(2026, 12, 14, 15, 40)),
        )
        ..put('o2', sampleOrder());
      // Mon 11:50 PM in Manila.
      await _openBoard(
        tester,
        orders,
        device: device,
        now: DateTime.utc(2026, 12, 14, 15, 50),
      );
      expect(_card('o1'), findsOneWidget);

      // Tue 12:10 AM: Monday's order leaves Done today; nothing rings.
      await tester.pumpWidget(
        _storeScreen(
          orders,
          device: device,
          now: DateTime.utc(2026, 12, 14, 16, 10),
        ),
      );
      await tester.pumpAndSettle();
      expect(_card('o1'), findsNothing);
      expect(_card('o2'), findsOneWidget);
      expect(device.rings, 0);
    });

    testWidgets(
      "a new order rings once; a receipt arriving rings; orders already there don't",
      (tester) async {
        final device = FakeDeviceServices();
        final orders = FakeOrderRepository()
          ..put('o1', sampleOrder())
          ..put('o2', _checking());
        await _openBoard(tester, orders, device: device);
        expect(device.rings, 0);

        orders.put('o3', sampleOrder());
        await tester.pumpAndSettle();
        expect(device.rings, 1);

        orders.storeSets('o3', {
          'payment': {'state': 'checking'},
        });
        await tester.pumpAndSettle();
        expect(device.rings, 2);

        // Moving an order along doesn't ring.
        orders.storeSets('o1', {'status': 'cancelled'});
        await tester.pumpAndSettle();
        expect(device.rings, 2);
      },
    );

    testWidgets('the badge counts orders with a receipt waiting', (
      tester,
    ) async {
      final orders = FakeOrderRepository()
        ..put('o1', _checking())
        ..put('o2', _checking())
        // Not paid yet: nothing to check.
        ..put('o3', sampleOrder());
      await _openBoard(tester, orders);
      Finder inBar(String text) => find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(text),
      );
      expect(inBar('2'), findsOneWidget);
      expect(find.text('Check payment'), findsNWidgets(2));

      orders.storeSets('o1', {
        'status': 'confirmed',
        'payment': {'state': 'received'},
      });
      await tester.pumpAndSettle();
      expect(inBar('1'), findsOneWidget);

      orders.storeSets('o2', {'status': 'declined', 'reason': 'Too busy'});
      await tester.pumpAndSettle();
      expect(inBar('1'), findsNothing);
      expect(inBar('0'), findsNothing);
    });

    testWidgets('search by code', (tester) async {
      final orders = FakeOrderRepository()
        ..put('o1', sampleOrder())
        ..put('o2', sampleOrder())
        ..put('o3', sampleOrder());
      await _openBoard(tester, orders);
      final start = pickupCode('o2').substring(0, 2);
      expect(
        [pickupCode('o1'), pickupCode('o3')].where((c) => c.startsWith(start)),
        isEmpty,
      );

      expect(
        find.widgetWithText(TextField, 'Find by pickup code'),
        findsOneWidget,
      );
      final search = find.byType(TextField);
      await tester.enterText(search, ' ${start.toLowerCase()} ');
      await tester.pumpAndSettle();
      expect(_card('o2'), findsOneWidget);
      expect(_card('o1'), findsNothing);
      expect(_card('o3'), findsNothing);

      await tester.enterText(search, 'ZZ');
      await tester.pumpAndSettle();
      expect(_card('o2'), findsNothing);
      expect(find.text('No orders with that code.'), findsOneWidget);
    });

    testWidgets('an empty board says new orders ring', (tester) async {
      await _openBoard(tester, FakeOrderRepository());
      expect(
        find.text(
          'No orders right now. New orders ring while this screen is open.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      "a customer's message rings and shows on the board; reading it doesn't "
      'ring',
      (tester) async {
        final device = FakeDeviceServices();
        final orders = FakeOrderRepository()..put('o1', _paid('confirmed'));
        await _openBoard(tester, orders, device: device);
        expect(device.rings, 0);

        orders.otherSideSends('o1', ChatSide.customer, 'Hi');
        await tester.pumpAndSettle();
        expect(device.rings, 1);
        expect(find.text('1 new message'), findsOneWidget);

        final seen = OrderRecord.fromMap('o1', orders.placed['o1']!).chatCount;
        await orders.markChatRead('o1', ChatSide.store, seen);
        await tester.pumpAndSettle();
        expect(device.rings, 1);
        expect(find.text('1 new message'), findsNothing);
      },
    );

    testWidgets('the Orders tab badge counts unread chats', (tester) async {
      await _openBoard(
        tester,
        FakeOrderRepository()
          ..put('o1', _paid('preparing', chat: {'count': 1, 'storeUnread': 1})),
      );
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
    });
  });

  group("The store's order screen", () {
    testWidgets('the order screen shows what to check', (tester) async {
      final orders = FakeOrderRepository()..put('o1', _checking());
      orders.receipts['o1'] = tinyJpeg();
      await _openBoard(tester, orders);
      await _openOrder(tester, 'o1');

      expect(find.text('Ana Santos'), findsOneWidget);
      expect(find.text('Pickup: Today · 2:30 PM'), findsOneWidget);
      expect(find.text('Iced Latte × 1'), findsOneWidget);
      expect(find.text('Chicken Rice × 1'), findsOneWidget);
      expect(find.text('Amount to check in GCash: ₱186'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('Reference: 1234567890123'), findsOneWidget);
      expect(find.text('Check payment'), findsOneWidget);
    });

    testWidgets('Call dials the customer, and the receipt opens large', (
      tester,
    ) async {
      final device = FakeDeviceServices();
      final orders = FakeOrderRepository()..put('o1', _checking(ref: null));
      orders.receipts['o1'] = tinyJpeg();
      await _openBoard(tester, orders, device: device);
      await _openOrder(tester, 'o1');
      expect(find.text('No reference number'), findsOneWidget);

      await _press(tester, 'Call');
      expect(device.calls, ['09171234567']);

      await tester.tap(find.byType(Image));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.byType(Image)),
        findsOneWidget,
      );
    });

    testWidgets(
      'Payment received confirms; Start preparing, Ready for pickup, Picked up move it along',
      (tester) async {
        final orders = FakeOrderRepository()..put('o1', _checking());
        await _openBoard(tester, orders);
        await _openOrder(tester, 'o1');

        await _press(tester, 'Payment received');
        expect(_status(orders, 'o1'), 'confirmed');
        expect(_payment(orders, 'o1')['state'], 'received');
        expect(_payment(orders, 'o1')['ref'], '1234567890123');

        await _press(tester, 'Start preparing');
        expect(_status(orders, 'o1'), 'preparing');
        await _press(tester, 'Ready for pickup');
        expect(_status(orders, 'o1'), 'ready');
        await _press(tester, 'Picked up');
        expect(_status(orders, 'o1'), 'pickedUp');

        // Finished: nothing left to tap.
        expect(_button('Picked up'), findsNothing);
        expect(_button('Decline order'), findsNothing);
        expect(find.text('Picked up'), findsOneWidget);
      },
    );

    testWidgets(
      'once paid, moving the order along keeps the receipt (no new download)',
      (tester) async {
        var now = _nineAm;
        final orders = FakeOrderRepository(
          clock: () => now = now.add(const Duration(minutes: 1)),
        )..put('o1', _paid('confirmed', updatedAt: _nineAm));
        orders.receipts['o1'] = tinyJpeg();
        await _openBoard(tester, orders);
        await _openOrder(tester, 'o1');
        expect(find.byType(Image), findsOneWidget);
        final loads = orders.receiptLoads;

        await _press(tester, 'Start preparing');
        await _press(tester, 'Ready for pickup');
        expect(_status(orders, 'o1'), 'ready');
        expect(orders.receiptLoads, loads);
        expect(find.byType(Image), findsOneWidget);
      },
    );

    testWidgets('waiting for a payment, the store can only decline', (
      tester,
    ) async {
      final orders = FakeOrderRepository()
        ..put('o1', sampleOrder())
        ..put(
          'o2',
          sampleOrder(
            payment: const {'state': 'rejected', 'note': 'Amount was ₱100'},
          ),
        );
      await _openBoard(tester, orders);

      await _openOrder(tester, 'o1');
      expect(find.text("Waiting for the customer's payment."), findsOneWidget);
      expect(_button('Payment received'), findsNothing);
      expect(_button('Decline order'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await _openOrder(tester, 'o2');
      expect(
        find.text('Waiting for the customer to send the receipt again.'),
        findsOneWidget,
      );
      expect(_button('Payment received'), findsNothing);
      expect(_button('Decline order'), findsOneWidget);
    });

    testWidgets('Payment not found asks for a reason and rejects', (
      tester,
    ) async {
      final orders = FakeOrderRepository()..put('o1', _checking());
      await _openBoard(tester, orders);
      await _openOrder(tester, 'o1');

      await _press(tester, 'Payment not found');
      expect(find.text("Why couldn't you find the payment?"), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Reason'),
        'Amount was ₱100',
      );
      await _press(tester, 'Send');

      expect(_status(orders, 'o1'), 'sent');
      expect(_payment(orders, 'o1')['state'], 'rejected');
      expect(_payment(orders, 'o1')['note'], 'Amount was ₱100');
      expect(
        find.text('Waiting for the customer to send the receipt again.'),
        findsOneWidget,
      );
    });

    testWidgets('Decline offers quick reasons', (tester) async {
      final orders = FakeOrderRepository()..put('o1', _paid('confirmed'));
      await _openBoard(tester, orders);
      await _openOrder(tester, 'o1');

      await _press(tester, 'Decline order');
      expect(find.text('Why are you declining?'), findsOneWidget);
      for (final pick in ['Sold out', 'Too busy', 'Store closed']) {
        expect(find.text(pick), findsOneWidget);
      }
      expect(find.text('Not picked up'), findsOneWidget);

      await _press(tester, 'Send');
      expect(find.text('Give a reason (up to 120 characters)'), findsOneWidget);
      expect(_status(orders, 'o1'), 'confirmed');

      await tester.tap(find.text('Too busy'));
      await tester.pumpAndSettle();
      await _press(tester, 'Send');
      expect(_status(orders, 'o1'), 'declined');
      expect(orders.placed['o1']!['reason'], 'Too busy');
      expect(find.text('Declined'), findsOneWidget);
    });

    testWidgets('closing the reason sheet changes nothing', (tester) async {
      final orders = FakeOrderRepository()..put('o1', _paid('ready'));
      await _openBoard(tester, orders);
      await _openOrder(tester, 'o1');

      await _press(tester, 'Decline order');
      await tester.tapAt(const Offset(250, 20));
      await tester.pumpAndSettle();
      expect(find.text('Why are you declining?'), findsNothing);
      expect(_status(orders, 'o1'), 'ready');
      expect(orders.changeCalls, 0);
    });

    testWidgets('a failed change says so and nothing moves', (tester) async {
      final orders = FakeOrderRepository()..put('o1', _paid('confirmed'));
      await _openBoard(tester, orders);
      await _openOrder(tester, 'o1');

      orders.failChanges = 1;
      await _press(tester, 'Start preparing');
      expect(find.text(notSavedMessage), findsOneWidget);
      expect(_status(orders, 'o1'), 'confirmed');
      expect(_button('Start preparing'), findsOneWidget);
    });

    testWidgets('when the customer cancelled first, the owner is told', (
      tester,
    ) async {
      final orders = FakeOrderRepository()..put('o1', _checking());
      await _openBoard(tester, orders);
      await _openOrder(tester, 'o1');

      // The customer's cancel, not yet heard on this phone.
      orders.put(
        'o1',
        sampleOrder(
          status: 'cancelled',
          payment: const {'state': 'checking', 'ref': '1234567890123'},
          updatedAt: _nineAm,
        ),
        notify: false,
      );
      await _press(tester, 'Payment received');
      expect(find.text(orderChangedMessage), findsOneWidget);
      expect(_status(orders, 'o1'), 'cancelled');

      orders.notify();
      await tester.pumpAndSettle();
      expect(find.text('Cancelled'), findsOneWidget);
      expect(_button('Payment received'), findsNothing);
      expect(_button('Decline order'), findsNothing);
    });

    testWidgets('the order screen offers Chat with Ana Santos, as the store', (
      tester,
    ) async {
      await _openBoard(
        tester,
        FakeOrderRepository()..put('o1', _paid('preparing')),
      );
      await _openOrder(tester, 'o1');
      await _press(tester, 'Chat with Ana Santos');
      expect(
        tester.widget<OrderChatScreen>(find.byType(OrderChatScreen)).side,
        ChatSide.store,
      );
    });
  });
}
