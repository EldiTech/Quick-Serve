import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/chat/order_chat_screen.dart';
import 'package:quickserve/device/device_services.dart';
import 'package:quickserve/order/order_record.dart';
import 'package:quickserve/order/order_repository.dart';
import 'package:quickserve/orders/order_parts.dart';
import 'package:quickserve/orders/order_track_screen.dart';
import 'package:quickserve/orders/pay_card.dart';
import 'package:quickserve/stores/store_data.dart';

import 'support/fake_device.dart';
import 'support/fake_orders.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

class _World {
  _World(this.orders, this.device);
  final FakeOrderRepository orders;
  final FakeDeviceServices device;
}

/// The order o1 (Drip & Co, ₱186, pickup today 2:30 PM) on its screen, at
/// Tue 15 Dec 2026, 10:00 AM in Manila.
Future<_World> _open(
  WidgetTester tester, {
  Map<String, dynamic>? order,
  FakeOrderRepository? orders,
  Store? store,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 2600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final world = _World(
    orders ?? (FakeOrderRepository()..put('o1', order ?? sampleOrder())),
    FakeDeviceServices(),
  );
  await tester.pumpWidget(
    testApp(
      home: const OrderTrackScreen(orderId: 'o1'),
      orders: world.orders,
      stores: FakeStoreRepository(
        stores: [store ?? sampleStore()],
        images: {'drip-and-co/qr1': tinyJpeg()},
      ),
      device: world.device,
    ),
  );
  await tester.pumpAndSettle();
  return world;
}

Finder get _refField =>
    find.widgetWithText(TextField, 'Reference number (optional)');

Finder get _payImages =>
    find.descendant(of: find.byType(PayCard), matching: find.byType(Image));

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

Future<void> _addReceipt(WidgetTester tester, _World world) async {
  world.device.nextPick = PickedImage(tinyJpeg(), 4, 4);
  await _tap(tester, 'Add receipt');
}

int _step(WidgetTester tester) =>
    tester.widget<OrderSteps>(find.byType(OrderSteps)).current;

void main() {
  testWidgets('shows the code, the headline and the steps', (tester) async {
    await _open(tester);
    expect(find.text(pickupCode('o1')), findsOneWidget);
    expect(find.text('Show this at the counter'), findsOneWidget);
    expect(find.text('Order sent to Drip & Co'), findsOneWidget);
    expect(_step(tester), 0);
    expect(find.text('Pickup: Today · 2:30 PM'), findsOneWidget);
    expect(find.text('Iced Latte × 1'), findsOneWidget);
    expect(find.text('₱186'), findsOneWidget);
  });

  testWidgets('the Pay card shows the amount, QR, name and number', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text('Pay ₱186 to Drip & Co with GCash'), findsOneWidget);
    expect(_payImages, findsOneWidget);
    expect(find.text('Juan D. · 0917 123 4567'), findsOneWidget);
  });

  testWidgets('Save QR to Photos and Copy number use the phone', (
    tester,
  ) async {
    final world = await _open(tester);
    await _tap(tester, 'Save QR to Photos');
    expect(world.device.saved.keys, ['gcash-qr-drip-and-co']);
    expect(
      find.text('Saved to Photos. In GCash, tap Pay QR, then Upload QR.'),
      findsOneWidget,
    );

    await _tap(tester, 'Copy number');
    expect(world.device.copied, ['09171234567']);
    expect(find.text('Number copied'), findsOneWidget);

    world.device.saveResult = false;
    await _tap(tester, 'Save QR to Photos');
    expect(
      find.text("Couldn't save the QR. Use Copy number instead."),
      findsOneWidget,
    );
  });

  testWidgets(
    'sending proof uploads the receipt, then marks the payment checking',
    (tester) async {
      final world = await _open(tester);
      await _addReceipt(tester, world);
      expect(find.text('Change receipt'), findsOneWidget);
      await tester.enterText(_refField, '1234 5678 90123');
      await _tap(tester, 'Send proof');

      expect(world.orders.receipts['o1'], isNotNull);
      expect(world.orders.placed['o1']!['payment'], {
        'state': 'checking',
        'ref': '1234567890123',
      });
      expect(
        find.text('Payment sent. Drip & Co is checking it.'),
        findsOneWidget,
      );
      // The steps stay on Sent until the store answers.
      expect(_step(tester), 0);
    },
  );

  testWidgets('a reference with letters is refused', (tester) async {
    final world = await _open(tester);
    await _addReceipt(tester, world);
    await tester.enterText(_refField, '12AB');
    await _tap(tester, 'Send proof');
    expect(find.text('Digits only, up to 13'), findsOneWidget);
    expect(world.orders.uploadCalls, 0);

    // 14 digits is one too many.
    await tester.enterText(_refField, '12345678901234');
    await _tap(tester, 'Send proof');
    expect(find.text('Digits only, up to 13'), findsOneWidget);
    expect(world.orders.uploadCalls, 0);
  });

  testWidgets('a failed upload keeps the receipt and the state', (
    tester,
  ) async {
    final world = await _open(tester);
    world.orders.failUploads = 1;
    await _addReceipt(tester, world);
    await _tap(tester, 'Send proof');

    expect(find.text(receiptNotSentMessage), findsOneWidget);
    expect(find.text('Change receipt'), findsOneWidget);
    // The QR and the chosen receipt.
    expect(_payImages, findsNWidgets(2));
    expect(world.orders.placed['o1']!['payment'], {'state': 'due'});

    await _tap(tester, 'Send proof');
    expect(world.orders.placed['o1']!['payment'], {'state': 'checking'});
    expect(
      find.text('Payment sent. Drip & Co is checking it.'),
      findsOneWidget,
    );
  });

  testWidgets('a too-big picture says so', (tester) async {
    final world = await _open(tester);
    world.device.pickTooBig = true;
    await _tap(tester, 'Add receipt');
    expect(find.text(pictureTooBigMessage), findsOneWidget);
    expect(find.text('Add receipt'), findsOneWidget);
  });

  testWidgets('a rejected payment says why and shows the Pay card again', (
    tester,
  ) async {
    final world = await _open(
      tester,
      order: sampleOrder(payment: {'state': 'checking'}),
    );
    expect(
      find.text('Payment sent. Drip & Co is checking it.'),
      findsOneWidget,
    );

    world.orders.storeSets('o1', {
      'payment': {'state': 'rejected', 'note': 'Amount was ₱100'},
    });
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Drip & Co couldn't find your payment: Amount was ₱100. "
        'Send the receipt again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Pay ₱186 to Drip & Co with GCash'), findsOneWidget);
  });

  testWidgets("the store's changes show live", (tester) async {
    final world = await _open(
      tester,
      order: sampleOrder(payment: {'state': 'checking'}),
    );
    world.orders.storeSets('o1', {
      'status': 'confirmed',
      'payment': {'state': 'received'},
    });
    await tester.pumpAndSettle();
    expect(find.text('Drip & Co confirmed your payment'), findsOneWidget);
    expect(_step(tester), 1);
    expect(find.byType(PayCard), findsNothing);

    world.orders.storeSets('o1', {'status': 'preparing'});
    await tester.pumpAndSettle();
    expect(find.text('Drip & Co is preparing your order'), findsOneWidget);
    expect(_step(tester), 2);
  });

  testWidgets(
    'declined shows the reason and the refund line; cancelled says so',
    (tester) async {
      final world = await _open(
        tester,
        order: sampleOrder(
          status: 'declined',
          reason: 'Out of milk',
          payment: {'state': 'received'},
        ),
      );
      expect(find.text('Declined by Drip & Co'), findsOneWidget);
      expect(find.text('“Out of milk”'), findsOneWidget);
      expect(
        find.text(
          'If you paid, Drip & Co will send it back by GCash. Call them if '
          "it doesn't arrive.",
        ),
        findsOneWidget,
      );
      expect(find.byType(OrderSteps), findsNothing);
      expect(find.byType(PayCard), findsNothing);
      expect(find.text('Cancel order'), findsNothing);

      world.orders.put('o1', sampleOrder(status: 'cancelled'));
      await tester.pumpAndSettle();
      expect(find.text('You cancelled this order.'), findsOneWidget);
      expect(find.byType(OrderSteps), findsNothing);
      expect(find.byType(PayCard), findsNothing);
      expect(find.text('Cancel order'), findsNothing);
    },
  );

  testWidgets('cancel asks first, then cancels', (tester) async {
    final world = await _open(
      tester,
      order: sampleOrder(payment: {'state': 'checking'}),
    );
    final cancel = find.widgetWithText(OutlinedButton, 'Cancel order');

    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(find.text('Cancel this order?'), findsOneWidget);
    expect(
      find.text(
        "You've sent a payment. Drip & Co will need to send it back; call "
        'them.',
      ),
      findsOneWidget,
    );
    await _tap(tester, 'Keep order');
    expect(world.orders.placed['o1']!['status'], 'sent');
    expect(world.orders.changeCalls, 0);

    await tester.tap(cancel);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Cancel order'),
      ),
    );
    await tester.pumpAndSettle();
    expect(world.orders.placed['o1']!['status'], 'cancelled');
    expect(find.text('You cancelled this order.'), findsOneWidget);
  });

  testWidgets('no Cancel once payment is confirmed', (tester) async {
    await _open(
      tester,
      order: sampleOrder(status: 'confirmed', payment: {'state': 'received'}),
    );
    expect(find.text('Drip & Co confirmed your payment'), findsOneWidget);
    expect(find.text('Cancel order'), findsNothing);
  });

  testWidgets('Get directions and Call store use the phone', (tester) async {
    final world = await _open(tester);
    await _tap(tester, 'Get directions');
    expect(world.device.maps.single.address, '12 Rizal St, Manila');
    expect(world.device.maps.single.geo, (lat: 14.5995, lng: 120.9842));

    await _tap(tester, 'Call store');
    expect(world.device.calls, ['09171234567']);
  });

  testWidgets('a load error offers Try again', (tester) async {
    final orders = FakeOrderRepository()
      ..put('o1', sampleOrder())
      ..failWatch = true;
    await _open(tester, orders: orders);
    expect(
      find.text("Couldn't load this order. Check your connection."),
      findsOneWidget,
    );

    orders.failWatch = false;
    await _tap(tester, 'Try again');
    expect(find.text('Order sent to Drip & Co'), findsOneWidget);
  });

  testWidgets('a part-1 order (no payment) can be paid', (tester) async {
    await _open(tester, order: sampleOrder(payment: null));
    expect(find.text('Pay ₱186 to Drip & Co with GCash'), findsOneWidget);
  });

  testWidgets("a store without GCash: the card says to call", (tester) async {
    await _open(tester, store: sampleStore(gcash: false));
    expect(
      find.text("Drip & Co hasn't set up GCash. Call them about paying."),
      findsOneWidget,
    );
    expect(find.text('Send proof'), findsNothing);
  });

  testWidgets('Chat with the store appears once the payment is confirmed', (
    tester,
  ) async {
    final world = await _open(tester);
    expect(find.text('Chat with Drip & Co'), findsNothing);
    world.orders.storeSets('o1', {
      'status': 'confirmed',
      'payment': {'state': 'received'},
    });
    await tester.pumpAndSettle();
    expect(find.text('Chat with Drip & Co'), findsOneWidget);
    await _tap(tester, 'Chat with Drip & Co');
    expect(find.byType(OrderChatScreen), findsOneWidget);
  });

  testWidgets(
    'a finished order with messages offers See chat; one without offers '
    'nothing',
    (tester) async {
      Map<String, dynamic> done({Map<String, Object?>? chat}) => sampleOrder(
        status: 'pickedUp',
        payment: {'state': 'received'},
        chat: chat,
      );
      final world = await _open(tester, order: done(chat: {'count': 2}));
      expect(find.text('See chat'), findsOneWidget);
      world.orders.put('o1', done());
      await tester.pumpAndSettle();
      expect(find.text('See chat'), findsNothing);
      expect(find.textContaining('Chat with'), findsNothing);
    },
  );
}
