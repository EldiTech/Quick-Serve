import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/order/cart.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';
import 'package:quickserve/stores/store_repository.dart';
import 'package:quickserve/stores/store_screen.dart';
import 'package:quickserve/theme/app_theme.dart';

const _colors = [Color(0xFF3F74CC), Color(0xFF1D4FA3)];

class _Shop implements StoreRepository {
  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;

  _Shop(this.menu);
  final List<Product> menu;

  @override
  Stream<List<Store>> watchStores() => Stream.value(const []);

  @override
  Stream<List<Product>> watchMenu(String storeId) => Stream.value(menu);
}

const drip = Store(
  'Drip & Co',
  'Food and Beverages',
  _colors,
  id: 'drip-and-co',
  categories: ['Beverages', 'Food'],
  sectionCategories: {
    'Premium': 'Beverages',
    'Rice Meals': 'Food',
    'Sinkers': 'Beverages',
    'Food extras': 'Food',
  },
  addons: [Addon('Sinkers', 'Pearls', 10), Addon('Food extras', 'Egg', 15)],
);

const latte = Product(
  id: 'latte',
  name: 'Iced Latte',
  price: 89,
  section: 'Premium',
  sizes: [ProductSize('Medium', 89), ProductSize('Large', 98)],
  choiceGroups: [
    ChoiceGroup(
      name: 'Sugar',
      options: [ChoiceOption('0%', 0), ChoiceOption('50%', 0, isDefault: true)],
    ),
  ],
);

const rice = Product(
  id: 'rice',
  name: 'Chicken Rice',
  price: 120,
  section: 'Rice Meals',
);

const mocha = Product(
  id: 'mocha',
  name: 'Mocha',
  price: 95,
  section: 'Premium',
  available: false,
);

Future<MemoryCartStorage> _open(
  WidgetTester tester, {
  String? saved,
  List<Product> menu = const [latte, rice, mocha],
}) async {
  final storage = MemoryCartStorage()..saved = saved;
  await tester.pumpWidget(
    StoreScope(
      repository: _Shop(menu),
      child: CartScope(
        storage: storage,
        child: MaterialApp(
          theme: buildQuickServeTheme(),
          home: const StoreScreen(store: drip),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return storage;
}

CartController _cart(WidgetTester tester) =>
    CartScope.read(tester.element(find.byType(StoreScreen)));

Finder _button(String text) => find.widgetWithText(FilledButton, text);

Future<void> _tapProduct(WidgetTester tester, String name) async {
  await tester.tap(find.text(name).first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('choose a size, set the quantity, add to the order', (
    tester,
  ) async {
    await _open(tester);
    await _tapProduct(tester, 'Iced Latte');
    expect(_button('Choose a size'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(_button('Choose a size')).onPressed,
      isNull,
    );

    await tester.tap(find.text('Large'));
    await tester.pump();
    expect(_button('Add to order · ₱98'), findsOneWidget);

    await tester.tap(find.byTooltip('More'));
    await tester.pump();
    expect(_button('Add to order · ₱196'), findsOneWidget);

    await tester.tap(_button('Add to order · ₱196'));
    await tester.pumpAndSettle();
    final draft = _cart(tester).draft!;
    expect(draft.lines.single.qty, 2);
    expect(draft.lines.single.size!.name, 'Large');
    expect(draft.lines.single.choices.single.name, '50%');
    expect(draft.total, 196);
    expect(find.text('Added to your order'), findsOneWidget);
  });

  testWidgets('a food item gets food add-ons, not drink ones', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Food').first);
    await tester.pumpAndSettle();
    await _tapProduct(tester, 'Chicken Rice');
    expect(find.text('Egg'), findsOneWidget);
    expect(find.text('Pearls'), findsNothing);
    expect(_button('Add to order · ₱120'), findsOneWidget);
    await tester.tap(find.text('Egg'));
    await tester.pump();
    expect(_button('Add to order · ₱135'), findsOneWidget);
  });

  testWidgets('a drink gets its add-ons and the default choice', (
    tester,
  ) async {
    await _open(tester);
    await _tapProduct(tester, 'Iced Latte');
    expect(find.text('Pearls'), findsOneWidget);
    expect(find.text('Egg'), findsNothing);
    final sugar = tester.widget<RadioGroup<String>>(
      find.ancestor(
        of: find.text('50%'),
        matching: find.byType(RadioGroup<String>),
      ),
    );
    expect(sugar.groupValue, '50%');
  });

  testWidgets('a full order says so and adds nothing', (tester) async {
    final full = OrderDraft(
      storeId: 'drip-and-co',
      storeName: 'Drip & Co',
      lines: [
        for (var i = 0; i < maxLines; i++)
          OrderLine(
            id: 'l$i',
            productId: 'p$i',
            name: 'Item $i',
            basePrice: 10,
          ),
      ],
    );
    await _open(tester, saved: jsonEncode(full.toJson()));
    await _tapProduct(tester, 'Iced Latte');
    await tester.tap(find.text('Large'));
    await tester.pump();
    await tester.tap(_button('Add to order · ₱98'));
    await tester.pumpAndSettle();
    expect(find.text('Your order is full'), findsOneWidget);
    expect(_cart(tester).draft!.lines, hasLength(maxLines));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(_button('Add to order · ₱98'), findsOneWidget); // sheet stays
  });

  testWidgets('a sold-out product cannot be added', (tester) async {
    await _open(tester);
    await _tapProduct(tester, 'Mocha');
    expect(tester.widget<FilledButton>(_button('Sold out')).onPressed, isNull);
  });

  testWidgets('adding from another store asks first', (tester) async {
    final papa = OrderDraft(
      storeId: 'papa-chefs',
      storeName: "Papa Chef's",
      lines: const [
        OrderLine(id: 'x', productId: 'wrap', name: 'Wrap', basePrice: 150),
      ],
    );
    await _open(tester, saved: jsonEncode(papa.toJson()));
    await _tapProduct(tester, 'Iced Latte');
    await tester.tap(find.text('Large'));
    await tester.pump();
    await tester.tap(_button('Add to order · ₱98'));
    await tester.pumpAndSettle();
    expect(find.text('Start a new order?'), findsOneWidget);
    expect(
      find.text(
        "You have an order from Papa Chef's. Starting one from Drip & Co removes it.",
      ),
      findsOneWidget,
    );

    await tester.tap(find.text("Keep Papa Chef's order"));
    await tester.pumpAndSettle();
    expect(_cart(tester).draft!.storeId, 'papa-chefs');
    expect(_button('Add to order · ₱98'), findsOneWidget); // sheet stays

    await tester.tap(_button('Add to order · ₱98'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start new order'));
    await tester.pumpAndSettle();
    final draft = _cart(tester).draft!;
    expect(draft.storeId, 'drip-and-co');
    expect(draft.lines.single.productId, 'latte');
  });
}
