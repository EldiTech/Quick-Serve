import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/order/cart.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/order/order_screen.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';
import 'package:quickserve/stores/store_repository.dart';
import 'package:quickserve/theme/app_theme.dart';

const _colors = [Color(0xFF3F74CC), Color(0xFF1D4FA3)];
const _drip = Store(
  'Drip & Co',
  'Beverages',
  _colors,
  id: 'drip-and-co',
  addons: [Addon('Sinkers', 'Pearls', 10)],
);

const _latte = Product(
  id: 'latte',
  name: 'Iced Latte',
  price: 89,
  sizes: [ProductSize('Medium', 89), ProductSize('Large', 98)],
);
const _rice = Product(id: 'rice', name: 'Chicken Rice', price: 88);

class _Shop implements StoreRepository {
  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;

  _Shop(this.menu, [this.stores]);
  final List<Product> menu;
  final Stream<List<Store>>? stores;

  @override
  Stream<List<Store>> watchStores() => stores ?? Stream.value(const [_drip]);

  @override
  Stream<List<Product>> watchMenu(String storeId) => Stream.value(menu);
}

const _latteLine = OrderLine(
  id: 'a',
  productId: 'latte',
  name: 'Iced Latte',
  basePrice: 89,
  size: ChosenOption('Size', 'Large', 98),
  addons: [ChosenOption('Sinkers', 'Pearls', 10)],
);
const _riceLine = OrderLine(
  id: 'b',
  productId: 'rice',
  name: 'Chicken Rice',
  basePrice: 88,
);

Future<void> _open(
  WidgetTester tester, {
  List<Product> menu = const [_latte, _rice],
  List<OrderLine> lines = const [_latteLine, _riceLine],
  Stream<List<Store>>? stores,
}) async {
  final saved = jsonEncode(
    OrderDraft(
      storeId: 'drip-and-co',
      storeName: 'Drip & Co',
      lines: lines,
    ).toJson(),
  );
  await tester.pumpWidget(
    StoreScope(
      repository: _Shop(menu, stores),
      child: CartScope(
        storage: MemoryCartStorage()..saved = saved,
        child: MaterialApp(
          theme: buildQuickServeTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const OrderScreen(store: _drip),
                    ),
                  ),
                  child: const Text('Store page'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Store page'));
  await tester.pumpAndSettle();
}

CartController _cart(WidgetTester tester) =>
    CartScope.read(tester.element(find.byType(OrderScreen)));

Finder _checkout(String text) => find.widgetWithText(FilledButton, text);

void main() {
  _orderScreenBelowAnother();
  testWidgets('lists each line with its choices and the total', (tester) async {
    await _open(tester);
    expect(find.text('Your order'), findsOneWidget);
    expect(find.text('Large · Pearls'), findsOneWidget);
    expect(find.text('Chicken Rice'), findsOneWidget);
    expect(find.text('₱108'), findsOneWidget);
    expect(_checkout('Checkout · ₱196'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(_checkout('Checkout · ₱196')).onPressed,
      isNotNull,
    );
  });

  testWidgets('more and less change the quantity; less at 1 removes', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    expect(_cart(tester).draft!.lines.first.qty, 2);
    expect(_checkout('Checkout · ₱304'), findsOneWidget);
    await tester.tap(find.byTooltip('Less').last);
    await tester.pumpAndSettle();
    expect(_cart(tester).draft!.lines.map((l) => l.id), ['a']);
  });

  testWidgets('the bin removes a line', (tester) async {
    await _open(tester);
    await tester.tap(find.byTooltip('Remove').last);
    await tester.pumpAndSettle();
    expect(find.text('Chicken Rice'), findsNothing);
  });

  testWidgets('tapping a line opens it for editing', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Large · Pearls'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(FilledButton, 'Update item · ₱108'),
      findsOneWidget,
    );
    await tester.tap(find.text('Medium'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Update item · ₱99'));
    await tester.pumpAndSettle();
    expect(find.text('Medium · Pearls'), findsOneWidget);
    expect(_cart(tester).draft!.lines.first.id, 'a');
  });

  testWidgets('a sold-out item blocks checkout until it is removed', (
    tester,
  ) async {
    await _open(
      tester,
      menu: const [
        _latte,
        Product(id: 'rice', name: 'Chicken Rice', price: 88, available: false),
      ],
    );
    expect(find.text('Sold out'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(_checkout('Checkout · ₱108')).onPressed,
      isNull,
    );
    await tester.tap(find.text('Remove sold-out items'));
    await tester.pumpAndSettle();
    expect(find.text('Chicken Rice'), findsNothing);
    expect(
      tester.widget<FilledButton>(_checkout('Checkout · ₱108')).onPressed,
      isNotNull,
    );
  });

  testWidgets('a product gone from the menu is flagged', (tester) async {
    await _open(tester, menu: const [_latte]);
    expect(find.text('No longer on the menu'), findsOneWidget);
  });

  testWidgets('a removed option asks to edit the line', (tester) async {
    await _open(
      tester,
      menu: const [
        Product(
          id: 'latte',
          name: 'Iced Latte',
          price: 89,
          sizes: [ProductSize('Medium', 89)],
        ),
        _rice,
      ],
    );
    expect(find.text('Options changed, tap to edit'), findsOneWidget);
    expect(find.text('Remove sold-out items'), findsNothing);
  });

  testWidgets('a removed size can be fixed by editing the line', (
    tester,
  ) async {
    await _open(
      tester,
      menu: const [
        Product(
          id: 'latte',
          name: 'Iced Latte',
          price: 89,
          sizes: [ProductSize('Medium', 89)],
        ),
        _rice,
      ],
    );
    await tester.tap(find.text('Options changed, tap to edit'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Choose a size'), findsOneWidget);
    await tester.tap(find.text('Medium'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Update item · ₱99'));
    await tester.pumpAndSettle();
    expect(find.text('Options changed, tap to edit'), findsNothing);
    expect(find.text('Medium · Pearls'), findsOneWidget);
  });

  testWidgets('a price that went up is shown and used', (tester) async {
    await _open(
      tester,
      menu: const [
        Product(
          id: 'latte',
          name: 'Iced Latte',
          price: 89,
          sizes: [ProductSize('Medium', 89), ProductSize('Large', 110)],
        ),
        _rice,
      ],
    );
    expect(find.text('Prices updated'), findsOneWidget);
    expect(_checkout('Checkout · ₱208'), findsOneWidget);
  });

  testWidgets('tapping a sold-out or gone line says what to do', (
    tester,
  ) async {
    await _open(
      tester,
      menu: const [
        Product(id: 'rice', name: 'Chicken Rice', price: 88, available: false),
      ],
    );
    await tester.tap(find.text('Chicken Rice'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.text('Chicken Rice is sold out right now. Remove it to check out.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Iced Latte'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.text('Iced Latte is no longer on the menu. Remove it to check out.'),
      findsOneWidget,
    );
  });

  testWidgets('a store that changes an add-on price is followed', (
    tester,
  ) async {
    final stores = StreamController<List<Store>>.broadcast();
    await _open(tester, stores: stores.stream);
    expect(_checkout('Checkout · ₱196'), findsOneWidget);
    stores.add(const [
      Store(
        'Drip & Co',
        'Beverages',
        _colors,
        id: 'drip-and-co',
        addons: [Addon('Sinkers', 'Pearls', 15)],
      ),
    ]);
    await tester.pumpAndSettle();
    expect(_checkout('Checkout · ₱201'), findsOneWidget);
    await stores.close();
  });

  testWidgets('removing the last line goes back to the store', (tester) async {
    await _open(tester, lines: const [_riceLine]);
    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderScreen), findsNothing);
    expect(find.text('Store page'), findsOneWidget);
  });
}

void _orderScreenBelowAnother() {
  testWidgets(
    'when the order empties under another page, only the order screen goes',
    (tester) async {
      await _open(tester);
      final nav = Navigator.of(tester.element(find.byType(OrderScreen)));
      final cart = _cart(tester);
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Order sent')),
        ),
      );
      await tester.pumpAndSettle();
      cart.clear();
      await tester.pumpAndSettle();
      expect(find.text('Order sent'), findsOneWidget);
      nav.pop();
      await tester.pumpAndSettle();
      expect(find.text('Store page'), findsOneWidget);
    },
  );
}
