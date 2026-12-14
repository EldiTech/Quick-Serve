import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/order/fit.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';

const storeColors = [Color(0xFF3F74CC), Color(0xFF1D4FA3)];

Product product({required String section}) =>
    Product(id: 'p', name: 'P', price: 50, section: section);

const drip = Store(
  'Drip & Co',
  'Food and Beverages',
  storeColors,
  categories: ['Food', 'Beverages'],
  sectionCategories: {
    'Premium': 'Beverages',
    'Rice Meals': 'Food',
    'Sinkers': 'Beverages',
    'Food extras': 'Food',
  },
  addons: [Addon('Sinkers', 'Pearls', 10), Addon('Food extras', 'Egg', 15)],
);

const unli = Store(
  'UnliChix',
  'Food',
  storeColors,
  categories: ['Food'],
  addons: [
    Addon('Wings Barkada', 'Additional bilao', 70),
    Addon('', 'Gravy', 10),
  ],
);

void main() {
  test('drinks get drink add-ons, food gets food add-ons', () {
    expect(
      addonsFor(drip, product(section: 'Premium'), {}).map((a) => a.name),
      ['Pearls'],
    );
    expect(
      addonsFor(drip, product(section: 'Rice Meals'), {}).map((a) => a.name),
      ['Egg'],
    );
  });

  test('a group named like a section shows only on that section', () {
    final sections = {'Wings Barkada', 'Silog'};
    expect(
      addonsFor(
        unli,
        product(section: 'Wings Barkada'),
        sections,
      ).map((a) => a.name),
      ['Additional bilao'],
    );
    expect(addonsFor(unli, product(section: 'Silog'), sections), isEmpty);
  });

  test('unfiled groups stay off food', () {
    // "Gravy" has no group at all, and UnliChix only sells food.
    expect(addonsFor(unli, product(section: 'Silog'), {'Silog'}), isEmpty);
  });

  test('unfiled groups show on items that are not food', () {
    const cafe = Store(
      'Kape',
      'Beverages',
      storeColors,
      categories: ['Beverages'],
      addons: [Addon('Toppings', 'Cream', 15)],
    );
    expect(
      addonsFor(cafe, product(section: 'Coffee'), {'Coffee'}),
      hasLength(1),
    );
  });

  test("an item's kind: its section's category, else the store's only one", () {
    expect(itemKind(drip, product(section: 'Premium')), 'Beverages');
    expect(itemKind(drip, product(section: 'Unsorted')), isNull);
    expect(itemKind(unli, product(section: 'Silog')), 'Food');
    const old = Store('Old', 'Food', storeColors);
    expect(itemKind(old, product(section: 'Any')), 'Food');
    const shop = Store('Shop', 'Pharmacy', storeColors);
    expect(itemKind(shop, product(section: 'Any')), isNull);
  });
}
