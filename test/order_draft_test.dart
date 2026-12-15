import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';

const _colors = [Color(0xFF3F74CC), Color(0xFF1D4FA3)];

const _store = Store(
  'Drip & Co',
  'Beverages',
  _colors,
  id: 'drip-and-co',
  addons: [
    Addon('Sinkers', 'Pearls', 10),
    Addon('Toppings', 'Salty cream', 15),
  ],
);

const _latte = Product(
  id: 'latte',
  name: 'Iced Latte',
  price: 89,
  sizes: [ProductSize('Medium', 89), ProductSize('Large', 98)],
  choiceGroups: [
    ChoiceGroup(
      name: 'Sugar',
      min: 1,
      options: [ChoiceOption('0%', 0), ChoiceOption('50%', 0)],
    ),
  ],
);

const _rice = Product(id: 'rice', name: 'Rice Meal', price: 120);

OrderLine _latteLine({int qty = 1}) => OrderLine(
  id: 'l1',
  productId: 'latte',
  name: 'Iced Latte',
  basePrice: 89,
  size: const ChosenOption('Size', 'Large', 98),
  choices: const [ChosenOption('Sugar', '50%', 0)],
  addons: const [
    ChosenOption('Sinkers', 'Pearls', 10),
    ChosenOption('Toppings', 'Salty cream', 15),
  ],
  note: 'less ice',
  qty: qty,
);

const _riceLine = OrderLine(
  id: 'l2',
  productId: 'rice',
  name: 'Rice Meal',
  basePrice: 120,
  qty: 1,
);

OrderDraft _draft(List<OrderLine> lines) =>
    OrderDraft(storeId: 'drip-and-co', storeName: 'Drip & Co', lines: lines);

void main() {
  group('a line', () {
    test('unit price is the size plus every extra; total times qty', () {
      final line = _latteLine(qty: 2);
      expect(line.unitPrice, 123);
      expect(line.lineTotal, 246);
    });

    test('without a size it uses the base price', () {
      expect(_riceLine.unitPrice, 120);
    });

    test('summary lists the choices in one line', () {
      expect(
        _latteLine().summary,
        'Large · 50% sugar · Pearls · Salty cream · “less ice”',
      );
      expect(_riceLine.summary, '');
    });

    test("a choice that already names its group doesn't repeat it", () {
      expect(choiceLabel(const ChosenOption('Ice', 'No ice', 0)), 'No ice');
      expect(
        choiceLabel(const ChosenOption('Sugar', 'Less Sugar', 0)),
        'Less Sugar',
      );
      expect(choiceLabel(const ChosenOption('Sugar', '50%', 0)), '50% sugar');
      expect(choiceLabel(const ChosenOption('Milk', 'Oat', 0)), 'Oat milk');
      // A word inside another word isn't the group's name.
      expect(choiceLabel(const ChosenOption('Ice', 'Juice', 0)), 'Juice ice');
    });

    test('sameAs: same product, options and note', () {
      expect(_latteLine().sameAs(_latteLine(qty: 3)), isTrue);
      expect(_latteLine().sameAs(_riceLine), isFalse);
    });
  });

  group('the order', () {
    test('count and total add up the lines', () {
      final d = _draft([_latteLine(qty: 2), _riceLine]);
      expect(d.count, 3);
      expect(d.total, 366);
    });

    test('JSON round trip keeps everything', () {
      final d = OrderDraft(
        storeId: 'drip-and-co',
        storeName: 'Drip & Co',
        orderId: 'abc',
        lines: [_latteLine(qty: 2), _riceLine],
      );
      final back = OrderDraft.fromJson(jsonDecode(jsonEncode(d.toJson())))!;
      expect(back.orderId, 'abc');
      expect(back.storeName, 'Drip & Co');
      expect(back.lines.first.summary, d.lines.first.summary);
      expect(back.lines.first.qty, 2);
      expect(back.total, d.total);
      expect(back.lines.last.size, isNull);
    });

    test('anything malformed reads as no order, never throws', () {
      expect(OrderDraft.fromJson('garbage'), isNull);
      expect(OrderDraft.fromJson({'storeId': 3}), isNull);
      expect(OrderDraft.fromJson(null), isNull);
      expect(
        OrderDraft.fromJson({
          'storeId': 's',
          'storeName': 'S',
          'lines': [
            {'id': 1},
          ],
        }),
        isNull,
      );
    });
  });

  group('re-pricing from the live menu', () {
    test('a product that is gone', () {
      final lines = reprice(_draft([_riceLine]), const [_latte], _store);
      expect(lines.single.state, LineState.gone);
    });

    test('a sold-out product', () {
      const soldOut = Product(
        id: 'rice',
        name: 'Rice Meal',
        price: 120,
        available: false,
      );
      final lines = reprice(_draft([_riceLine]), const [soldOut], _store);
      expect(lines.single.state, LineState.soldOut);
    });

    test('a price that went up', () {
      const dearer = Product(
        id: 'latte',
        name: 'Iced Latte',
        price: 89,
        sizes: [ProductSize('Medium', 89), ProductSize('Large', 105)],
        choiceGroups: [
          ChoiceGroup(
            name: 'Sugar',
            options: [ChoiceOption('0%', 0), ChoiceOption('50%', 0)],
          ),
        ],
      );
      final line = reprice(_draft([_latteLine()]), const [
        dearer,
      ], _store).single;
      expect(line.state, LineState.ok);
      expect(line.unitPrice, 130);
      expect(line.priceChanged, isTrue);
    });

    test('an unchanged line', () {
      final line = reprice(_draft([_latteLine()]), const [
        _latte,
        _rice,
      ], _store).single;
      expect(line.state, LineState.ok);
      expect(line.priceChanged, isFalse);
      expect(line.unitPrice, 123);
    });

    test("the priced line carries every option at today's price", () {
      const dearer = Store(
        'Drip & Co',
        'Beverages',
        _colors,
        id: 'drip-and-co',
        addons: [
          Addon('Sinkers', 'Pearls', 12),
          Addon('Toppings', 'Salty cream', 15),
        ],
      );
      final p = reprice(_draft([_latteLine()]), const [_latte], dearer).single;
      expect(p.live.addons.first.price, 12);
      expect(p.live.size!.price, 98);
      expect(p.live.note, 'less ice');
      expect(p.unitPrice, p.live.unitPrice);
      expect(p.unitPrice, 125);
    });

    test('an add-on the store removed', () {
      const fewer = Store(
        'Drip & Co',
        'Beverages',
        _colors,
        id: 'drip-and-co',
        addons: [Addon('Toppings', 'Salty cream', 15)],
      );
      final line = reprice(_draft([_latteLine()]), const [
        _latte,
      ], fewer).single;
      expect(line.state, LineState.optionsChanged);
    });

    test('an add-on that no longer fits the item', () {
      // The store has since filed Sinkers under Beverages; rice is Food.
      const filed = Store(
        'Drip & Co',
        'Food and Beverages',
        _colors,
        id: 'drip-and-co',
        categories: ['Food', 'Beverages'],
        sectionCategories: {'Meals': 'Food', 'Sinkers': 'Beverages'},
        addons: [Addon('Sinkers', 'Pearls', 10)],
      );
      const meal = Product(
        id: 'rice',
        name: 'Rice Meal',
        price: 120,
        section: 'Meals',
      );
      const line = OrderLine(
        id: 'l2',
        productId: 'rice',
        name: 'Rice Meal',
        basePrice: 120,
        addons: [ChosenOption('Sinkers', 'Pearls', 10)],
      );
      final priced = reprice(_draft([line]), const [meal], filed).single;
      expect(priced.state, LineState.optionsChanged);
    });

    test('a choice or size that is gone', () {
      const noLarge = Product(
        id: 'latte',
        name: 'Iced Latte',
        price: 89,
        sizes: [ProductSize('Medium', 89)],
        choiceGroups: [
          ChoiceGroup(name: 'Sugar', options: [ChoiceOption('50%', 0)]),
        ],
      );
      expect(
        reprice(_draft([_latteLine()]), const [noLarge], _store).single.state,
        LineState.optionsChanged,
      );
    });

    test('a line missing a choice the product now requires', () {
      const required = Product(
        id: 'latte',
        name: 'Iced Latte',
        price: 89,
        sizes: [ProductSize('Medium', 89), ProductSize('Large', 98)],
        choiceGroups: [
          ChoiceGroup(name: 'Sugar', options: [ChoiceOption('50%', 0)]),
          ChoiceGroup(name: 'Ice', min: 1, options: [ChoiceOption('Less', 0)]),
        ],
      );
      expect(
        reprice(_draft([_latteLine()]), const [required], _store).single.state,
        LineState.optionsChanged,
      );
    });

    test('the total counts only lines that can be ordered', () {
      final lines = reprice(_draft([_latteLine(qty: 2), _riceLine]), const [
        _latte,
      ], _store);
      expect(pricedTotal(lines), 246);
      expect(canCheckOut(lines), isFalse);
      expect(canCheckOut(lines.take(1).toList()), isTrue);
      expect(canCheckOut(const []), isFalse);
    });
  });
}
