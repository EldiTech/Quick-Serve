import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/home/home_screen.dart';
import 'package:quickserve/order/cart.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';
import 'package:quickserve/stores/store_repository.dart';
import 'package:quickserve/stores/store_screen.dart';
import 'package:quickserve/theme/app_theme.dart';
import 'package:quickserve/widgets/store_card.dart';

const _colors = [Color(0xFF3F74CC), Color(0xFF1D4FA3)];
const _drip = Store('Drip & Co', 'Beverages', _colors, id: 'drip-and-co');
const _papa = Store("Papa Chef's", 'Food', _colors, id: 'papa-chefs');

class _Shop implements StoreRepository {
  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;

  @override
  Stream<List<Store>> watchStores() => Stream.value(const [_drip, _papa]);

  @override
  Stream<List<Product>> watchMenu(String storeId) => Stream.value(const [
    Product(id: 'latte', name: 'Iced Latte', price: 98),
    Product(id: 'rice', name: 'Chicken Rice', price: 88),
  ]);
}

String _saved() => jsonEncode(
  const OrderDraft(
    storeId: 'drip-and-co',
    storeName: 'Drip & Co',
    lines: [
      OrderLine(id: 'a', productId: 'latte', name: 'Iced Latte', basePrice: 98),
      OrderLine(
        id: 'b',
        productId: 'rice',
        name: 'Chicken Rice',
        basePrice: 88,
      ),
    ],
  ).toJson(),
);

Future<void> _pump(WidgetTester tester, Widget home, {String? saved}) async {
  await tester.pumpWidget(
    StoreScope(
      repository: _Shop(),
      child: CartScope(
        storage: MemoryCartStorage()..saved = saved,
        child: MaterialApp(
          theme: buildQuickServeTheme(),
          home: Scaffold(body: home),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _cards() => const Row(
  children: [
    SizedBox(width: 164, height: 200, child: StoreCard(store: _drip)),
    SizedBox(width: 164, height: 200, child: StoreCard(store: _papa)),
  ],
);

void main() {
  testWidgets('no order: no bar, badge or Home card', (tester) async {
    await _pump(tester, const StoreScreen(store: _drip));
    expect(find.textContaining('View order'), findsNothing);
    await _pump(tester, _cards());
    expect(find.textContaining('Your order'), findsNothing);
    await _pump(tester, const HomeScreen());
    expect(find.textContaining('You have an order'), findsNothing);
  });

  testWidgets('the store page shows the order bar', (tester) async {
    await _pump(tester, const StoreScreen(store: _drip), saved: _saved());
    expect(find.text('2 items · ₱186 · View order'), findsOneWidget);
  });

  testWidgets("another store's page has no bar", (tester) async {
    await _pump(tester, const StoreScreen(store: _papa), saved: _saved());
    expect(find.textContaining('View order'), findsNothing);
  });

  testWidgets('only the store with the order gets the badge', (tester) async {
    await _pump(tester, _cards(), saved: _saved());
    expect(find.text('Your order · 2'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(StoreCard, 'Drip & Co'),
        matching: find.text('Your order · 2'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Home says you have an order, and clearing it removes all', (
    tester,
  ) async {
    await _pump(tester, const HomeScreen(), saved: _saved());
    expect(find.text('You have an order from Drip & Co'), findsOneWidget);
    expect(find.text('2 items · ₱186'), findsOneWidget);

    CartScope.read(tester.element(find.byType(HomeScreen))).clear();
    await tester.pumpAndSettle();
    expect(find.textContaining('You have an order'), findsNothing);
  });

  testWidgets("Home's Open goes to the store page", (tester) async {
    await _pump(tester, const HomeScreen(), saved: _saved());
    await tester.tap(find.widgetWithText(FilledButton, 'Open'));
    await tester.pumpAndSettle();
    expect(find.byType(StoreScreen), findsOneWidget);
    expect(find.text('2 items · ₱186 · View order'), findsOneWidget);
  });

  testWidgets('one item says "1 item"', (tester) async {
    await _pump(
      tester,
      const StoreScreen(store: _drip),
      saved: jsonEncode(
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
      ),
    );
    expect(find.text('1 item · ₱98 · View order'), findsOneWidget);
  });
}
