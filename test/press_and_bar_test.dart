import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/order/cart.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/stores/store_screen.dart';
import 'package:quickserve/theme/transitions.dart';
import 'package:quickserve/widgets/store_card.dart';

import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

const _latte = OrderLine(
  id: 'a',
  productId: 'latte',
  name: 'Iced Latte',
  basePrice: 98,
);

/// Drip & Co's page, with nothing in the order yet.
Future<void> _openStore(
  WidgetTester tester, {
  bool reduceMotion = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final store = sampleStore();
  await tester.pumpWidget(
    testApp(
      home: StoreScreen(store: store),
      stores: FakeStoreRepository(stores: [store]),
      reduceMotion: reduceMotion,
    ),
  );
  await tester.pumpAndSettle();
}

void _add(WidgetTester tester, OrderLine line) =>
    CartScope.read(tester.element(find.byType(StoreScreen)))
        .add(sampleStore(), line);

void main() {
  testWidgets('a store card presses in and still opens its store', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 164,
              height: 240,
              child: StoreCard(store: sampleStore()),
            ),
          ),
        ),
        stores: FakeStoreRepository(stores: [sampleStore()]),
      ),
    );
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(StoreCard)),
    );
    await tester.pump();
    await tester.pump(BrandMotion.press);
    final press = find.descendant(
      of: find.byType(StoreCard),
      matching: find.byType(AnimatedScale),
    );
    expect(tester.widget<AnimatedScale>(press).scale, BrandMotion.pressScale);
    expect(
      tester
          .widget<ScaleTransition>(
            find.descendant(of: press, matching: find.byType(ScaleTransition)),
          )
          .scale
          .value,
      closeTo(BrandMotion.pressScale, 0.001),
    );

    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(StoreScreen), findsOneWidget);
  });

  testWidgets('the order bar slides up when the first item goes in', (
    tester,
  ) async {
    await _openStore(tester);
    _add(tester, _latte);
    await tester.pump();
    await tester.pump(BrandMotion.settle ~/ 3);
    final bar = find.widgetWithText(FilledButton, '1 item · ₱98 · View order');
    final midway = tester.getTopLeft(bar).dy;

    await tester.pumpAndSettle();
    expect(tester.getTopLeft(bar).dy, lessThan(midway));
  });

  testWidgets("a second item makes the bag hop; the bar's words never double", (
    tester,
  ) async {
    await _openStore(tester);
    _add(tester, _latte);
    await tester.pumpAndSettle();

    _add(
      tester,
      const OrderLine(
        id: 'b',
        productId: 'latte',
        name: 'Iced Latte',
        basePrice: 98,
      ),
    );
    await tester.pump();
    expect(find.textContaining('View order'), findsOneWidget);
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpAndSettle();
    expect(find.text('2 items · ₱196 · View order'), findsOneWidget);
  });

  testWidgets('reduce motion: the bar is simply there', (tester) async {
    await _openStore(tester, reduceMotion: true);
    _add(tester, _latte);
    await tester.pump();
    expect(find.text('1 item · ₱98 · View order'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
