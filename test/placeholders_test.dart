import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/home/home_screen.dart';
import 'package:quickserve/stores/store_screen.dart';
import 'package:quickserve/stores/stores_screen.dart';
import 'package:quickserve/widgets/placeholders.dart';
import 'package:quickserve/widgets/skeleton.dart';
import 'package:quickserve/widgets/store_card.dart';

import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

HeldStoreRepository held() {
  final held = HeldStoreRepository();
  addTearDown(held.stores.close);
  addTearDown(held.menu.close);
  return held;
}

void main() {
  testWidgets(
    'Stores tab while loading: its header and placeholder cards, no spinner',
    (tester) async {
      final stores = held();
      await tester.pumpWidget(
        testApp(stores: stores, home: const StoresScreen()),
      );
      await tester.pump();
      expect(find.text('Stores'), findsOneWidget);
      expect(find.byType(StoreCardSkeleton), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      stores.stores.add([sampleStore()]);
      await tester.pumpAndSettle();
      expect(find.byType(StoreCard), findsOneWidget);
      expect(find.byType(StoreCardSkeleton), findsNothing);
    },
  );

  testWidgets('Home while loading: a placeholder row exactly as tall as the '
      'real one', (tester) async {
    await tester.pumpWidget(testApp(stores: held(), home: const HomeScreen()));
    await tester.pump();
    final row = find.byType(StoreRowSkeleton);
    expect(
      tester.getSize(row).height,
      StoreCard.rowHeight(tester.element(row)),
    );
  });

  testWidgets('store page while the menu loads: placeholder rows, no spinner', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(stores: held(), home: StoreScreen(store: sampleStore())),
    );
    await tester.pump();
    expect(find.byType(MenuSkeleton), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a quick answer never shows a placeholder', (tester) async {
    final stores = held();
    await tester.pumpWidget(testApp(stores: stores, home: const StoresScreen()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester.state<ShimmerState>(find.byType(Shimmer).first).showing,
      isFalse,
    );
    stores.stores.add([sampleStore()]);
    await tester.pump();
    expect(find.byType(Shimmer), findsNothing);
  });

  testWidgets('large text (2.0): the three placeholders fit', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final screen in <Widget>[
      const StoresScreen(),
      const HomeScreen(),
      StoreScreen(store: sampleStore()),
    ]) {
      await tester.pumpWidget(testApp(stores: held(), home: screen));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull, reason: '$screen');
    }
  });
}
