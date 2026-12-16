import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/orders/order_parts.dart';
import 'package:quickserve/orders/order_track_screen.dart';
import 'package:quickserve/theme/transitions.dart';
import 'package:quickserve/widgets/micro_motion.dart';
import 'package:quickserve/widgets/sparkle_burst.dart';

import 'support/fake_device.dart';
import 'support/fake_orders.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

/// The order o1 (Drip & Co) on its screen, at [status]. Opened with two
/// frames rather than by waiting for the screen to go still, which would
/// wait the pulse out.
Future<FakeOrderRepository> _open(
  WidgetTester tester, {
  required String status,
  bool reduceMotion = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 2600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final orders = FakeOrderRepository()..put('o1', sampleOrder(status: status));
  await tester.pumpWidget(
    testApp(
      home: const OrderTrackScreen(orderId: 'o1'),
      orders: orders,
      stores: FakeStoreRepository(
        stores: [sampleStore()],
        images: {'drip-and-co/qr1': tinyJpeg()},
      ),
      device: FakeDeviceServices(),
      reduceMotion: reduceMotion,
    ),
  );
  await tester.pump();
  await tester.pump();
  return orders;
}

/// The store changes o1 to [order]. The watch hands the change over on
/// the first frame and the screen shows it on the second.
Future<void> _change(
  WidgetTester tester,
  FakeOrderRepository orders,
  Map<String, dynamic> order,
) async {
  orders.put('o1', order);
  await tester.pump();
  await tester.pump();
}

bool _bursting(WidgetTester tester) =>
    tester.state<SparkleBurstState>(find.byType(SparkleBurst)).playing;

/// The step that holds the pulse, by its label.
String _pulsing(WidgetTester tester) {
  final step = find
      .ancestor(of: find.byType(PulseRing), matching: find.byType(Row))
      .first;
  return tester
      .widgetList<Text>(find.descendant(of: step, matching: find.byType(Text)))
      .single
      .data!;
}

void main() {
  testWidgets('the current step pulses three times, then rests', (
    tester,
  ) async {
    await _open(tester, status: 'preparing');
    expect(find.byType(PulseRing), findsOneWidget);
    expect(_pulsing(tester), 'Preparing');
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pump(
      BrandMotion.pulse * BrandMotion.pulses -
          const Duration(milliseconds: 100),
    );
    expect(tester.hasRunningAnimations, isTrue, reason: 'on its third pulse');
    // All told: three pulses and 100 ms.
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets(
    'a status change starts the pulse once on the new step and bursts Ready',
    (tester) async {
      final orders = await _open(tester, status: 'preparing');
      await tester.pump(
        BrandMotion.pulse * BrandMotion.pulses +
            const Duration(milliseconds: 100),
      );
      expect(tester.hasRunningAnimations, isFalse);

      await _change(tester, orders, sampleOrder(status: 'ready'));
      expect(_bursting(tester), isTrue);
      expect(find.byType(PulseRing), findsOneWidget);
      expect(_pulsing(tester), 'Ready for pickup');
      expect(tester.hasRunningAnimations, isTrue);

      await tester.pumpAndSettle();
      expect(_bursting(tester), isFalse);
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text('Ready for pickup at Drip & Co'), findsOneWidget);
    },
  );

  testWidgets('the burst does not replay when something else changes', (
    tester,
  ) async {
    final orders = await _open(tester, status: 'ready');
    await tester.pumpAndSettle();
    expect(_bursting(tester), isFalse);
    final steps = tester.widget(find.byType(OrderSteps));

    await _change(
      tester,
      orders,
      sampleOrder(status: 'ready', payment: {'state': 'received'}),
    );
    // The steps were built again, from the changed order.
    expect(identical(tester.widget(find.byType(OrderSteps)), steps), isFalse);
    expect(_bursting(tester), isFalse);
  });

  testWidgets('opening an order that is already ready bursts once', (
    tester,
  ) async {
    await _open(tester, status: 'ready');
    expect(_bursting(tester), isTrue);

    await tester.pumpAndSettle();
    expect(_bursting(tester), isFalse);
  });

  testWidgets('picked up: no pulse', (tester) async {
    await _open(tester, status: 'pickedUp');
    expect(find.byType(OrderSteps), findsOneWidget);
    expect(find.byType(PulseRing), findsNothing);
  });

  testWidgets('reduce motion: steps change without any motion', (tester) async {
    final orders = await _open(tester, status: 'preparing', reduceMotion: true);
    expect(tester.hasRunningAnimations, isFalse);

    await _change(tester, orders, sampleOrder(status: 'ready'));
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.text('Ready for pickup at Drip & Co'), findsOneWidget);
  });
}
