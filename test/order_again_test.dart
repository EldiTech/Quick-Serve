import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/order/cart.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/order/order_record.dart';
import 'package:quickserve/order/order_screen.dart';
import 'package:quickserve/orders/order_again.dart';
import 'package:quickserve/orders/order_track_screen.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';

import 'support/fake_orders.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

const _latte = Product(id: 'latte', name: 'Iced Latte', price: 98);
const _rice = Product(id: 'rice', name: 'Chicken Rice', price: 88);

/// Ana's picked-up order: Iced Latte ×1 and Chicken Rice ×1.
OrderRecord _order({List<Map<String, Object?>>? items}) {
  final data = sampleOrder(status: 'pickedUp', payment: {'state': 'received'});
  if (items != null) data['items'] = items;
  return OrderRecord.fromMap('o1', data);
}

RebuiltOrder _rebuild(List<Product> menu, {OrderRecord? order, Store? store}) {
  var n = 0;
  return rebuildLines(
    order ?? _order(),
    store ?? sampleStore(),
    menu,
    newLineId: () => 'line${n++}',
  );
}

void main() {
  group('rebuildLines', () {
    test("today's prices: the latte now costs 105", () {
      final rebuilt = _rebuild([
        const Product(id: 'latte', name: 'Iced Latte', price: 105),
        _rice,
      ]);
      expect(rebuilt.lines, hasLength(2));
      expect(rebuilt.lines.first.productId, 'latte');
      expect(rebuilt.lines.first.unitPrice, 105);
      expect(rebuilt.lines.map((l) => l.id), ['line0', 'line1']);
      expect(rebuilt.leftOut, isEmpty);
    });

    test('a sold-out item is left out', () {
      final rebuilt = _rebuild([
        const Product(
          id: 'latte',
          name: 'Iced Latte',
          price: 98,
          available: false,
        ),
        _rice,
      ]);
      expect(rebuilt.lines.single.productId, 'rice');
      expect(rebuilt.leftOut, [('Iced Latte', LeftOutReason.soldOut)]);
    });

    test('an item no longer on the menu is gone', () {
      final rebuilt = _rebuild([_latte]);
      expect(rebuilt.lines.single.productId, 'latte');
      expect(rebuilt.leftOut, [('Chicken Rice', LeftOutReason.gone)]);
    });

    test('a size the product no longer has: options changed', () {
      final order = _order(
        items: [
          {
            'productId': 'latte',
            'name': 'Iced Latte',
            'qty': 2,
            'unitPrice': 120,
            'lineTotal': 240,
            'note': 'less ice',
            'size': {'name': 'Large', 'price': 120},
            'choices': <Object?>[],
            'addons': <Object?>[],
          },
        ],
      );
      final menu = [
        const Product(
          id: 'latte',
          name: 'Iced Latte',
          price: 98,
          sizes: [ProductSize('Medium', 98)],
        ),
      ];
      final rebuilt = _rebuild(menu, order: order);
      expect(rebuilt.lines, isEmpty);
      expect(rebuilt.leftOut, [('Iced Latte', LeftOutReason.optionsChanged)]);

      // With the size back, the line keeps its size, qty and note.
      final back = _rebuild([
        const Product(
          id: 'latte',
          name: 'Iced Latte',
          price: 98,
          sizes: [ProductSize('Medium', 98), ProductSize('Large', 125)],
        ),
      ], order: order);
      final line = back.lines.single;
      expect(line.size?.name, 'Large');
      expect(line.unitPrice, 125);
      expect(line.qty, 2);
      expect(line.note, 'less ice');
    });

    test('an add-on the store no longer has: options changed', () {
      final order = _order(
        items: [
          {
            'productId': 'latte',
            'name': 'Iced Latte',
            'qty': 1,
            'unitPrice': 113,
            'lineTotal': 113,
            'note': '',
            'size': null,
            'choices': <Object?>[],
            'addons': [
              {'group': 'Add-ons', 'name': 'Pearls', 'price': 15},
            ],
          },
        ],
      );
      final rebuilt = _rebuild([_latte], order: order);
      expect(rebuilt.lines, isEmpty);
      expect(rebuilt.leftOut, [('Iced Latte', LeftOutReason.optionsChanged)]);
    });
  });

  group('orderAgainMessage', () {
    test('everything added', () {
      expect(orderAgainMessage(3, const []), 'Added 3 items.');
      expect(orderAgainMessage(1, const []), 'Added 1 item.');
    });

    test('some left out, with why', () {
      expect(
        orderAgainMessage(1, const [
          ('Iced Latte', LeftOutReason.soldOut),
          ('Ham Roll', LeftOutReason.gone),
        ]),
        'Added 1 item. Left out: Iced Latte (sold out), Ham Roll (no longer '
        'on the menu).',
      );
      expect(
        orderAgainMessage(2, const [
          ('Iced Latte', LeftOutReason.optionsChanged),
          ('Ham Roll', LeftOutReason.full),
        ]),
        'Added 2 items. Left out: Iced Latte (options changed), Ham Roll '
        '(your order is full).',
      );
    });

    test('nothing added', () {
      expect(
        orderAgainMessage(0, const [('Iced Latte', LeftOutReason.soldOut)]),
        'None of these items are available right now.',
      );
    });
  });

  group('Order again on the order screen', () {
    Future<FakeStoreRepository> open(
      WidgetTester tester, {
      List<Product> menu = const [_latte, _rice],
      String? savedCart,
      String status = 'pickedUp',
      bool menuFails = false,
    }) async {
      await tester.binding.setSurfaceSize(const Size(500, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final stores = FakeStoreRepository(
        stores: [sampleStore()],
        menus: {'drip-and-co': menu},
      )..menuFails = menuFails;
      await tester.pumpWidget(
        testApp(
          home: const OrderTrackScreen(orderId: 'o1'),
          orders: FakeOrderRepository()
            ..put(
              'o1',
              sampleOrder(status: status, payment: {'state': 'received'}),
            ),
          stores: stores,
          cart: savedCart == null
              ? null
              : (MemoryCartStorage()..saved = savedCart),
        ),
      );
      await tester.pumpAndSettle();
      return stores;
    }

    CartController cart(WidgetTester tester) =>
        CartScope.read(tester.element(find.byType(MaterialApp)));

    testWidgets('fills an empty cart and opens the order', (tester) async {
      await open(tester);
      await tester.tap(find.text('Order again'));
      await tester.pumpAndSettle();
      expect(find.byType(OrderScreen), findsOneWidget);
      expect(find.text('Added 2 items.'), findsOneWidget);
      final draft = cart(tester).draft!;
      expect(draft.storeId, 'drip-and-co');
      expect(draft.lines.map((l) => l.productId), ['latte', 'rice']);
    });

    testWidgets("another store's order: asks first; Keep leaves it", (
      tester,
    ) async {
      final papa = OrderDraft(
        storeId: 'papa-chefs',
        storeName: "Papa Chef's",
        lines: const [
          OrderLine(id: 'x', productId: 'wrap', name: 'Wrap', basePrice: 150),
        ],
      );
      await open(tester, savedCart: jsonEncode(papa.toJson()));
      await tester.tap(find.text('Order again'));
      await tester.pumpAndSettle();
      expect(find.text('Start a new order?'), findsOneWidget);
      expect(
        find.text(
          "You have an order from Papa Chef's. Starting one from Drip & Co "
          'removes it.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text("Keep Papa Chef's order"));
      await tester.pumpAndSettle();
      expect(find.byType(OrderScreen), findsNothing);
      final draft = cart(tester).draft!;
      expect(draft.storeId, 'papa-chefs');
      expect(draft.lines.single.productId, 'wrap');

      await tester.tap(find.text('Order again'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start new order'));
      await tester.pumpAndSettle();
      expect(find.byType(OrderScreen), findsOneWidget);
      expect(cart(tester).draft!.storeId, 'drip-and-co');
      expect(cart(tester).draft!.lines, hasLength(2));
    });

    testWidgets('an item already at the most per line: counts only what fit', (
      tester,
    ) async {
      final full = OrderDraft(
        storeId: 'drip-and-co',
        storeName: 'Drip & Co',
        lines: const [
          OrderLine(
            id: 'x',
            productId: 'latte',
            name: 'Iced Latte',
            basePrice: 98,
            qty: maxQty,
          ),
        ],
      );
      await open(tester, savedCart: jsonEncode(full.toJson()));
      await tester.tap(find.text('Order again'));
      await tester.pumpAndSettle();
      expect(
        find.text('Added 1 item. Left out: Iced Latte (your order is full).'),
        findsOneWidget,
      );
      expect(cart(tester).draft!.count, maxQty + 1);
    });

    testWidgets('everything sold out: says so, the cart stays as it was', (
      tester,
    ) async {
      await open(
        tester,
        menu: const [
          Product(id: 'latte', name: 'Iced Latte', price: 98, available: false),
          Product(
            id: 'rice',
            name: 'Chicken Rice',
            price: 88,
            available: false,
          ),
        ],
      );
      await tester.tap(find.text('Order again'));
      await tester.pumpAndSettle();
      expect(
        find.text('None of these items are available right now.'),
        findsOneWidget,
      );
      expect(find.byType(OrderScreen), findsNothing);
      expect(cart(tester).draft, isNull);
    });

    testWidgets("a menu that won't load says so", (tester) async {
      await open(tester, menuFails: true);
      await tester.tap(find.text('Order again'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          "Couldn't load the menu. Check your connection and try again.",
        ),
        findsOneWidget,
      );
      expect(cart(tester).draft, isNull);
    });

    testWidgets('only a finished order offers it', (tester) async {
      await open(tester, status: 'preparing');
      expect(find.text('Order again'), findsNothing);
    });
  });
}
