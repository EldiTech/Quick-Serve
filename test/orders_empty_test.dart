import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/shell/app_shell.dart';
import 'package:quickserve/stores/stores_screen.dart';
import 'package:quickserve/widgets/bag_receipt_art.dart';
import 'package:quickserve/widgets/page_parts.dart';

import 'support/fake_accounts.dart';
import 'support/fake_orders.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

double progressOf(WidgetTester t) =>
    (t
                .widget<CustomPaint>(
                  find.descendant(
                    of: find.byType(BagReceiptArt),
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!
            as BagReceiptPainter)
        .progress;

/// The Orders tab, signed in as user1abc unless [guest], without waiting
/// for it to settle.
Future<void> _show(
  WidgetTester tester,
  FakeOrderRepository orders, {
  bool guest = false,
  bool reduceMotion = false,
  Size surface = const Size(500, 2400),
}) async {
  await tester.binding.setSurfaceSize(surface);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    testApp(
      home: const AppShell(initialTab: AppTab.orders),
      accounts: guest
          ? FakeAccountRepository()
          : FakeAccountRepository.signedIn(),
      orders: orders,
      stores: FakeStoreRepository(stores: [sampleStore()]),
      reduceMotion: reduceMotion,
    ),
  );
}

void main() {
  testWidgets(
    'no orders: the bag drawing, the same words, and Browse stores still opens Stores',
    (tester) async {
      await _show(tester, FakeOrderRepository());
      await tester.pumpAndSettle();
      expect(find.byType(BagReceiptArt), findsOneWidget);
      expect(
        find.text('No orders yet. Your orders will show here.'),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Browse stores'));
      await tester.pumpAndSettle();
      expect(find.byType(StoresScreen), findsOneWidget);
    },
  );

  testWidgets('guest: the drawing above the same words and Log in', (
    tester,
  ) async {
    await _show(tester, FakeOrderRepository(), guest: true);
    await tester.pumpAndSettle();
    expect(find.byType(BagReceiptArt), findsOneWidget);
    expect(find.text('Log in to see your orders'), findsOneWidget);
    expect(
      find.text(
        'Orders are saved to your account, so you can follow them here.',
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Log in'), findsOneWidget);
    expect(
      tester.getRect(find.byType(BagReceiptArt)).bottom,
      lessThan(tester.getRect(find.text('Log in to see your orders')).top),
    );
  });

  testWidgets('the drawing plays once; with reduce motion it shows finished', (
    tester,
  ) async {
    await _show(tester, FakeOrderRepository());
    await tester.pump();
    expect(progressOf(tester), lessThan(1));
    await tester.pumpAndSettle();
    expect(progressOf(tester), 1);
    expect(tester.hasRunningAnimations, isFalse);

    await _show(tester, FakeOrderRepository(), guest: true, reduceMotion: true);
    await tester.pump();
    expect(progressOf(tester), 1);
  });

  testWidgets('a load error keeps its card and has no drawing', (tester) async {
    await _show(tester, FakeOrderRepository()..failWatch = true);
    await tester.pumpAndSettle();
    expect(
      find.text("Couldn't load your orders. Check your connection."),
      findsOneWidget,
    );
    expect(find.byType(BagReceiptArt), findsNothing);
    expect(find.byType(SoftCard), findsOneWidget);
    expect(find.byIcon(Icons.cloud_off_rounded), findsOneWidget);
  });

  testWidgets('small phone and large text (2.0): the empty page fits', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final guest in [false, true]) {
      await _show(
        tester,
        FakeOrderRepository(),
        guest: guest,
        surface: const Size(360, 640),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BagReceiptArt), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
