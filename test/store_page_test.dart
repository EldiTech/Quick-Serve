import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/search.dart';
import 'package:quickserve/stores/store_data.dart';
import 'package:quickserve/stores/store_repository.dart';
import 'package:quickserve/stores/store_screen.dart';
import 'package:quickserve/stores/stores_screen.dart';
import 'package:quickserve/theme/app_theme.dart';

import 'support/fake_device.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

/// A store list and menus to match, served from memory.
class _Shop implements StoreRepository {
  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;

  _Shop(this.stores, this.menu);
  final List<Store> stores;
  final Stream<List<Product>> menu;
  final asked = <String>[];

  @override
  Stream<List<Store>> watchStores() => Stream.value(stores);

  @override
  Stream<List<Product>> watchMenu(String storeId) {
    asked.add(storeId);
    return menu;
  }
}

/// One store whose menu names its pictures; records which pictures are
/// asked for.
class _PictureShop implements StoreRepository {
  _PictureShop(this.store, this.menu);
  final Store store;
  final List<Product> menu;
  final asked = <String>[];

  @override
  Future<Uint8List?> image(String storeId, String imageId) async {
    asked.add(imageId);
    return tinyJpeg();
  }

  @override
  Stream<List<Store>> watchStores() => Stream.value([store]);

  @override
  Stream<List<Product>> watchMenu(String storeId) => Stream.value(menu);
}

/// Stores that change while a page is open; one plain menu.
class _LiveShop implements StoreRepository {
  _LiveShop(this.stores);
  final Stream<List<Store>> stores;

  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;

  @override
  Stream<List<Store>> watchStores() => stores;

  @override
  Stream<List<Product>> watchMenu(String storeId) =>
      Stream.value(const [Product(id: 'latte', name: 'Iced Latte', price: 98)]);
}

/// A section's big heading in the list (the chips also carry section names).
Finder _sectionTitle(String name) => find.byWidgetPredicate(
  (w) => w is Text && w.data == name && w.style?.fontSize == 22,
);

Widget _app(StoreRepository repo, Widget home) => StoreScope(
  repository: repo,
  child: MaterialApp(theme: buildQuickServeTheme(), home: home),
);

const _latte = Product(
  id: 'a',
  name: 'Iced Latte',
  price: 38,
  section: 'Cà Phê Series',
  tags: ['Classic Coffee'],
  sizes: [ProductSize('Medium', 38), ProductSize('Large', 48)],
);
const _egg = Product(
  id: 'b',
  name: 'Egg Coffee',
  price: 88,
  section: 'Hello Vietnam',
  description: 'Venti size',
  available: false,
);

/// What tapping the button with this tooltip would do; null when it is off.
VoidCallback? _tapHandler(WidgetTester tester, String tooltip) => tester
    .widget<InkWell>(
      find.descendant(
        of: find.byTooltip(tooltip).first,
        matching: find.byType(InkWell),
      ),
    )
    .onTap;

/// Taps a filter chip, scrolling the chip row sideways first if it is off the edge.
Future<void> _tapChip(WidgetTester tester, String label) async {
  final row = find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is ListView && w.scrollDirection == Axis.horizontal,
    ),
    matching: find.byType(Scrollable),
  );
  final chip = find.descendant(of: row, matching: find.text(label));
  await tester.scrollUntilVisible(chip, 100, scrollable: row);
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

void main() {
  test('foldText ignores case and accents', () {
    expect(foldText('Cà Phê Sữa Đá'), 'ca phe sua da');
    expect(foldText('Café Ñandú'), 'cafe nandu');
    expect(matchesQuery('Cà Phê Sữa Đá', 'ca phe'), isTrue);
    expect(matchesQuery('Cà Phê Sữa Đá', 'PHE da'), isTrue);
    expect(matchesQuery('Cà Phê Sữa Đá', 'latte'), isFalse);
    expect(matchesQuery('Anything', '   '), isTrue);
  });

  group('Store.fromMap pictures and add-ons', () {
    test('reads a logo from a data address and the add-ons', () {
      final bytes = [1, 2, 3, 4];
      final s = Store.fromMap('x', {
        'name': 'Drip & Co',
        'image': 'data:image/jpeg;base64,${base64Encode(bytes)}',
        'addons': [
          {'group': 'Toppings', 'name': 'Salty cream', 'price': 15},
          {'group': 'Toppings'}, // no name: skipped
        ],
      });
      expect(s.image, bytes);
      expect(s.addons, hasLength(1));
      expect(s.addons.single.name, 'Salty cream');
      expect(s.addons.single.price, 15);
    });

    test('a broken or missing picture is just no picture', () {
      expect(Store.fromMap('x', {'name': 'A'}).image, isNull);
      expect(
        Store.fromMap('x', {'name': 'A', 'image': 'not a picture'}).image,
        isNull,
      );
      expect(
        Store.fromMap('x', {
          'name': 'A',
          'image': 'data:image/jpeg;base64,@@@',
        }).image,
        isNull,
      );
    });
  });

  group('Product.fromMap', () {
    test('reads sizes, tags and stock', () {
      final p = Product.fromMap('p1', {
        'name': ' Iced Latte ',
        'price': 38,
        'section': 'Cà Phê Series',
        'tags': ['Classic Coffee', ''],
        'available': false,
        'order': 4.0,
        'optionGroups': [
          {'name': 'Other', 'options': []},
          {
            'name': 'Size',
            'options': [
              {'name': 'Medium', 'price': 38},
              {'name': 'Large', 'price': 48},
            ],
          },
        ],
      });
      expect(p.name, 'Iced Latte');
      expect(p.tags, ['Classic Coffee']);
      expect(p.available, isFalse);
      expect(p.order, 4);
      expect(p.sizes.map((s) => '${s.name} ${s.price}'), [
        'Medium 38',
        'Large 48',
      ]);
    });

    test('names its picture by id, without the picture itself', () {
      final p = Product.fromMap('p3', {
        'name': 'Mocha',
        'image': {'id': 'img7', 'w': 480, 'h': 480},
      });
      expect(p.imageId, 'img7');
      expect(p.image, isNull);
      expect(Product.fromMap('p4', {'image': 'nope'}).imageId, isNull);
      expect(
        Product.fromMap('p5', {
          'image': {'id': ''},
        }).imageId,
        isNull,
      );
    });

    test('a half-filled product still loads', () {
      final p = Product.fromMap('p2', {});
      expect(p.name, 'Unnamed product');
      expect(p.price, 0);
      expect(p.available, isTrue);
      expect(p.sizes, isEmpty);
    });
  });

  test('pesos groups thousands', () {
    expect(pesos(65), '₱65');
    expect(pesos(1250), '₱1,250');
    expect(pesos(1234567), '₱1,234,567');
  });

  test('pageWindow keeps the ends and the neighbours', () {
    expect(pageWindow(1, 5), [1, 2, null, 5]);
    expect(pageWindow(3, 5), [1, 2, 3, 4, 5]);
    expect(pageWindow(5, 5), [1, null, 4, 5]);
    expect(pageWindow(1, 1), [1]);
    expect(pageWindow(6, 12), [1, null, 5, 6, 7, null, 12]);
  });

  group('the store page', () {
    final store = Store(
      'Drip & Co',
      'Beverages',
      storeTiles['bun']!,
      id: 'drip',
      addons: const [Addon('Toppings', 'Salty cream', 15)],
    );

    testWidgets('lists the menu by section with prices, sold-out and add-ons', (
      tester,
    ) async {
      final repo = _Shop([store], Stream.value(const [_egg, _latte]));
      await tester.pumpWidget(_app(repo, StoreScreen(store: store)));
      await tester.pumpAndSettle();

      expect(repo.asked, ['drip']);
      expect(find.text('Drip & Co'), findsOneWidget);
      // Sections follow the order the products arrive in.
      expect(_sectionTitle('Hello Vietnam'), findsOneWidget);
      expect(_sectionTitle('Cà Phê Series'), findsOneWidget);
      expect(find.text('Iced Latte'), findsOneWidget);
      expect(find.textContaining('₱38'), findsOneWidget);
      expect(find.textContaining('₱48'), findsOneWidget);
      expect(find.text('₱88'), findsOneWidget);
      expect(find.text('Sold out'), findsOneWidget);
      // Add-ons are not mixed into the menu; they have their own button.
      expect(find.textContaining('Salty cream'), findsNothing);
      expect(find.text('Products'), findsOneWidget);
      expect(find.text('Add-ons (1)'), findsOneWidget);
    });

    testWidgets(
      'the Add-ons button shows the add-ons on their own, and Products brings the menu back',
      (tester) async {
        final repo = _Shop([store], Stream.value(const [_egg, _latte]));
        await tester.pumpWidget(_app(repo, StoreScreen(store: store)));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Add-ons (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Toppings'), findsOneWidget);
        expect(find.textContaining('Salty cream'), findsOneWidget);
        expect(find.text('Iced Latte'), findsNothing);

        await tester.tap(find.text('Products'));
        await tester.pumpAndSettle();
        expect(find.text('Iced Latte'), findsOneWidget);
        expect(find.textContaining('Salty cream'), findsNothing);
      },
    );

    testWidgets('a store with no add-ons has no Add-ons button', (
      tester,
    ) async {
      final plain = Store('Plain', 'Food', storeTiles['royal']!, id: 'plain');
      final repo = _Shop([plain], Stream.value(const [_latte]));
      await tester.pumpWidget(_app(repo, StoreScreen(store: plain)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Add-ons'), findsNothing);
      expect(find.text('Iced Latte'), findsOneWidget);
      // No ordering terms, no notice.
      expect(find.text('Before you order'), findsNothing);
    });

    testWidgets("shows the store's ordering terms above the menu", (
      tester,
    ) async {
      final west = Store.fromMap('west-side', {
        'name': 'West Side',
        'category': 'Food',
        'pickupNote':
            '  Reserve at least 1–3 days ahead. No cancellation, no refund. ',
      });
      expect(
        west.note,
        'Reserve at least 1–3 days ahead. No cancellation, no refund.',
      );
      final repo = _Shop([west], Stream.value(const [_latte]));
      await tester.pumpWidget(_app(repo, StoreScreen(store: west)));
      await tester.pumpAndSettle();
      expect(find.text('Before you order'), findsOneWidget);
      expect(find.text(west.note), findsOneWidget);
      // It sits above the menu.
      expect(
        tester.getTopLeft(find.text('Before you order')).dy,
        lessThan(tester.getTopLeft(find.text('Iced Latte')).dy),
      );
    });

    testWidgets(
      "a package shows its name on the card and its dishes behind View",
      (tester) async {
        const package = Product(
          id: 'f',
          name: 'Package F',
          price: 8800,
          section: 'Packages',
          description:
              'Carbonara • Pork Hamonado • Chicken Sisig • Beef Salpicao • Fish Fillet • '
              'Chopsuey con Lechon • Oreo or Chocolate Cheesecake 10"',
        );
        final plain = Store('West Side', 'Food', storeTiles['bun']!, id: 'w');
        await tester.pumpWidget(
          _app(
            _Shop([plain], Stream.value(const [_egg, package])),
            StoreScreen(store: plain),
          ),
        );
        await tester.pumpAndSettle();
        // The card shows the name and a View button, not the dishes.
        expect(find.text('Package F'), findsOneWidget);
        expect(find.text('Fish Fillet'), findsNothing);
        // A one-line description stays on the card.
        expect(find.text('Venti size'), findsOneWidget);

        await tester.tap(find.widgetWithText(OutlinedButton, 'View'));
        await tester.pumpAndSettle();
        expect(find.text("What's included"), findsOneWidget);
        for (final dish in [
          'Carbonara',
          'Fish Fillet',
          'Oreo or Chocolate Cheesecake 10"',
        ]) {
          expect(find.text(dish), findsOneWidget);
        }
        // Only one View button: the plain product has none.
        expect(find.widgetWithText(OutlinedButton, 'View'), findsOneWidget);
      },
    );

    test('a note that is not text is ignored', () {
      expect(Store.fromMap('x', {'name': 'X', 'pickupNote': 42}).note, '');
      expect(Store.fromMap('x', {'name': 'X'}).note, '');
    });

    testWidgets('pages a long menu', (tester) async {
      tester.view.physicalSize = const Size(800, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final many = [
        for (var i = 1; i <= 25; i++)
          Product(
            id: 'p$i',
            name: 'Drink ${i.toString().padLeft(2, '0')}',
            price: 50,
            section: 'All',
            order: i,
          ),
      ];
      final repo = _Shop([store], Stream.value(many));
      await tester.pumpWidget(_app(repo, StoreScreen(store: store)));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Page 1 of 3 · Showing 1–10 of 25'),
        findsNWidgets(2),
      ); // above and below the list
      expect(find.text('Drink 01'), findsOneWidget);
      expect(find.text('Drink 10'), findsOneWidget);
      expect(find.text('Drink 11'), findsNothing);
      // Previous is off on the first page.
      expect(_tapHandler(tester, 'Previous page'), isNull);
      expect(_tapHandler(tester, 'Next page'), isNotNull);

      await tester.tap(find.byTooltip('Next page').first);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Page 2 of 3 · Showing 11–20 of 25'),
        findsNWidgets(2),
      ); // above and below the list
      expect(find.text('Drink 11'), findsOneWidget);
      expect(find.text('Drink 01'), findsNothing);

      await tester.tap(find.byTooltip('Page 3').first);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Page 3 of 3 · Showing 21–25 of 25'),
        findsNWidgets(2),
      ); // above and below the list
      expect(find.text('Drink 25'), findsOneWidget);
      expect(find.textContaining('Salty cream'), findsNothing);
      expect(_tapHandler(tester, 'Next page'), isNull);

      await tester.tap(find.byTooltip('Previous page').first);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Page 2 of 3 · Showing 11–20 of 25'),
        findsNWidgets(2),
      ); // above and below the list
    });

    testWidgets(
      "downloads only the open page's pictures, and the next page's ahead",
      (tester) async {
        tester.view.physicalSize = const Size(800, 6000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final menu = [
          for (var i = 1; i <= 35; i++)
            Product(
              id: 'p$i',
              name: 'Drink $i',
              price: 50,
              section: 'All',
              order: i,
              imageId: 'img$i',
            ),
        ];
        final repo = _PictureShop(store, menu);
        await tester.pumpWidget(_app(repo, StoreScreen(store: store)));
        await tester.pumpAndSettle();

        // Pages 1 and 2 of 4: pictures 1–20, none of the rest.
        expect(repo.asked.toSet(), {for (var i = 1; i <= 20; i++) 'img$i'});
        expect(find.bySemanticsLabel('Drink 1'), findsWidgets);

        await tester.tap(find.byTooltip('Next page').first);
        await tester.pumpAndSettle();
        // Page 2 was already in hand; page 3 comes in ahead. Nothing twice.
        expect(repo.asked.toSet(), {for (var i = 1; i <= 30; i++) 'img$i'});
        expect(repo.asked.length, repo.asked.toSet().length);

        await tester.tap(find.byTooltip('Previous page').first);
        await tester.pumpAndSettle();
        expect(repo.asked.length, 30); // page 1 again: nothing new
      },
    );

    testWidgets('a short menu has no page controls', (tester) async {
      final repo = _Shop([store], Stream.value(const [_latte, _egg]));
      await tester.pumpWidget(_app(repo, StoreScreen(store: store)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Showing'), findsNothing);
      expect(find.byTooltip('Next page'), findsNothing);
    });

    group('filters', () {
      const menu = [
        Product(
          id: '1',
          name: 'Cà Phê Sữa Đá',
          price: 50,
          section: 'Hello Vietnam',
          order: 1,
        ),
        Product(
          id: '2',
          name: 'Iced Latte',
          price: 38,
          section: 'Cà Phê Series',
          order: 2,
        ),
        Product(
          id: '3',
          name: 'Oreo Latte',
          price: 38,
          section: 'Cà Phê Series',
          order: 3,
          available: false,
        ),
        Product(
          id: '4',
          name: 'Mocha',
          price: 55,
          section: 'Premium',
          order: 4,
        ),
      ];

      Future<void> open(WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 4000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _app(_Shop([store], Stream.value(menu)), StoreScreen(store: store)),
        );
        await tester.pumpAndSettle();
      }

      testWidgets(
        'typing narrows the list, ignoring accents, and Clear brings it back',
        (tester) async {
          await open(tester);
          expect(find.text('Mocha'), findsOneWidget);

          await tester.enterText(find.byType(TextField), 'ca phe');
          await tester.pumpAndSettle();
          expect(find.text('Cà Phê Sữa Đá'), findsOneWidget);
          expect(
            find.text('Iced Latte'),
            findsOneWidget,
          ); // its section is Cà Phê Series
          expect(find.text('Mocha'), findsNothing);
          expect(find.text('3 of 4 products'), findsOneWidget);

          await tester.enterText(find.byType(TextField), 'oreo');
          await tester.pumpAndSettle();
          expect(find.text('Oreo Latte'), findsOneWidget);
          expect(find.text('Iced Latte'), findsNothing);

          await tester.tap(find.text('Clear filters'));
          await tester.pumpAndSettle();
          expect(find.text('Mocha'), findsOneWidget);
          expect(find.text('Iced Latte'), findsOneWidget);
          expect(find.textContaining(' of 4 products'), findsNothing);
        },
      );

      testWidgets(
        'a section chip shows only that section; tapping it again shows all',
        (tester) async {
          await open(tester);
          await _tapChip(tester, 'Premium');
          expect(find.text('Mocha'), findsOneWidget);
          expect(find.text('Iced Latte'), findsNothing);
          expect(find.text('1 of 4 products'), findsOneWidget);

          await _tapChip(tester, 'Premium');
          expect(find.text('Iced Latte'), findsOneWidget);
        },
      );

      testWidgets('Available only hides what is sold out', (tester) async {
        await open(tester);
        expect(find.text('Oreo Latte'), findsOneWidget);
        await _tapChip(tester, 'Available only');
        expect(find.text('Oreo Latte'), findsNothing);
        expect(find.text('Iced Latte'), findsOneWidget);
      });

      testWidgets('says so when nothing matches, and offers to clear', (
        tester,
      ) async {
        await open(tester);
        await tester.enterText(find.byType(TextField), 'zzzz');
        await tester.pumpAndSettle();
        expect(find.text('No products match.'), findsOneWidget);
        await tester.tap(find.text('Clear filters').last);
        await tester.pumpAndSettle();
        expect(find.text('No products match.'), findsNothing);
        expect(find.text('Mocha'), findsOneWidget);
      });

      testWidgets('changing a filter goes back to the first page', (
        tester,
      ) async {
        final many = [
          for (var i = 1; i <= 25; i++)
            Product(
              id: 'p$i',
              name: 'Drink ${i.toString().padLeft(2, '0')}',
              price: 50,
              section: 'All',
              order: i,
            ),
        ];
        tester.view.physicalSize = const Size(800, 6000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _app(_Shop([store], Stream.value(many)), StoreScreen(store: store)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Page 3').first);
        await tester.pumpAndSettle();
        expect(find.textContaining('Page 3 of 3'), findsNWidgets(2));

        await tester.enterText(find.byType(TextField), '1');
        await tester.pumpAndSettle();
        // Drink 01, 10–19 and 21: twelve matches, so two pages, starting on page 1.
        expect(
          find.textContaining('Page 1 of 2 · Showing 1–10 of 12'),
          findsNWidgets(2),
        ); // above and below the list
      });

      group('on a phone', () {
        Future<void> openPhone(WidgetTester tester, {int products = 95}) async {
          final many = [
            for (var i = 1; i <= products; i++)
              Product(
                id: 'p$i',
                name: 'Drink $i',
                price: 50,
                section: 'All',
                order: i,
              ),
          ];
          tester.view.physicalSize = const Size(390 * 3, 844 * 3);
          tester.view.devicePixelRatio = 3;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            _app(_Shop([store], Stream.value(many)), StoreScreen(store: store)),
          );
          await tester.pumpAndSettle();
        }

        testWidgets('the pager is a fixed stepper whose arrows never move', (
          tester,
        ) async {
          await openPhone(tester);
          expect(
            find.text('Page 1 of 10'),
            findsOneWidget,
          ); // the one above the list
          expect(
            find.byTooltip('Page 3'),
            findsNothing,
          ); // no numbered row to wrap
          final nextAt = tester.getCenter(find.byTooltip('Next page').first);
          final prevAt = tester.getCenter(
            find.byTooltip('Previous page').first,
          );

          for (var p = 2; p <= 6; p++) {
            await tester.tap(find.byTooltip('Next page').first);
            await tester.pumpAndSettle();
            expect(find.text('Page $p of 10'), findsWidgets);
            // Same place on every page, so a second tap lands on the same button.
            expect(tester.getCenter(find.byTooltip('Next page').first), nextAt);
            expect(
              tester.getCenter(find.byTooltip('Previous page').first),
              prevAt,
            );
          }
        });

        testWidgets('there is a second pager under the list that works too', (
          tester,
        ) async {
          await openPhone(tester);
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -20000),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Next page').last);
          await tester.pumpAndSettle();
          expect(find.text('Page 2 of 10'), findsWidgets);
          expect(find.text('Drink 11'), findsOneWidget);
        });

        testWidgets(
          'tapping the page count opens a picker that jumps to any page',
          (tester) async {
            await openPhone(tester);
            await tester.tap(find.text('Page 1 of 10'));
            await tester.pumpAndSettle();
            expect(find.text('Go to page'), findsOneWidget);
            expect(find.text('You are on page 1 of 10.'), findsOneWidget);

            await tester.tap(find.byTooltip('Go to page 7'));
            await tester.pumpAndSettle();
            expect(find.text('Go to page'), findsNothing);
            expect(find.text('Page 7 of 10'), findsWidgets);
            expect(find.text('Drink 61'), findsOneWidget);
          },
        );

        testWidgets('picking the page you are on just closes the picker', (
          tester,
        ) async {
          await openPhone(tester);
          await tester.tap(find.text('Page 1 of 10'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Go to page 1'));
          await tester.pumpAndSettle();
          expect(find.text('Go to page'), findsNothing);
          expect(find.text('Page 1 of 10'), findsWidgets);
        });
      });

      testWidgets('add-ons can be searched and filtered by group', (
        tester,
      ) async {
        final shop = Store(
          'Drip',
          'Beverages',
          storeTiles['bun']!,
          id: 'd',
          addons: const [
            Addon('Toppings', 'Salty cream', 15),
            Addon('Toppings', 'Cheesecake', 15),
            Addon('Sinkers', 'Pearls', 10),
          ],
        );
        tester.view.physicalSize = const Size(800, 3000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _app(
            _Shop([shop], Stream.value(const [_latte])),
            StoreScreen(store: shop),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add-ons (3)'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Pearls'), findsOneWidget);

        await _tapChip(tester, 'Sinkers');
        expect(find.textContaining('Pearls'), findsOneWidget);
        expect(find.textContaining('Cheesecake'), findsNothing);
        expect(find.text('1 of 3 add-ons'), findsOneWidget);

        await tester.tap(find.text('Clear filters'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'cheese');
        await tester.pumpAndSettle();
        expect(find.textContaining('Cheesecake'), findsOneWidget);
        expect(find.textContaining('Pearls'), findsNothing);
      });
    });

    testWidgets('says so when a store has no products yet', (tester) async {
      final repo = _Shop([store], Stream.value(const []));
      await tester.pumpWidget(
        _app(
          repo,
          StoreScreen(
            store: Store('Empty', 'Food', storeTiles['royal']!, id: 'e'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No products yet.'), findsOneWidget);
    });

    testWidgets('shows a retry when the menu cannot load', (tester) async {
      final repo = _Shop([store], Stream.error(Exception('offline')));
      await tester.pumpWidget(_app(repo, StoreScreen(store: store)));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't load the menu."), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('tapping a store card on the Stores tab opens its page', (
      tester,
    ) async {
      final repo = _Shop([store], Stream.value(const [_latte]));
      await tester.pumpWidget(_app(repo, const Scaffold(body: StoresScreen())));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Drip & Co'));
      await tester.pumpAndSettle();

      expect(find.byType(StoreScreen), findsOneWidget);
      expect(find.text('Iced Latte'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(StoreScreen), findsNothing);
    });
  });

  group('the header says where and when', () {
    Future<FakeDeviceServices> openStore(
      WidgetTester tester,
      Store store,
    ) async {
      final device = FakeDeviceServices();
      await tester.pumpWidget(
        testApp(
          home: StoreScreen(store: store),
          stores: FakeStoreRepository(
            stores: [store],
            menus: {
              'drip-and-co': const [
                Product(id: 'latte', name: 'Iced Latte', price: 98),
              ],
            },
          ),
          device: device,
        ),
      );
      await tester.pumpAndSettle();
      return device;
    }

    testWidgets('open status, prep time and address', (tester) async {
      await openStore(tester, sampleStore());
      expect(find.text('Open · closes 9:00 PM'), findsOneWidget);
      expect(find.text('Ready in about 15 min'), findsOneWidget);
      expect(find.text('12 Rizal St, Manila'), findsOneWidget);
    });

    testWidgets('a store that pauses while its page is open says so', (
      tester,
    ) async {
      final stores = StreamController<List<Store>>.broadcast();
      await tester.pumpWidget(
        testApp(
          home: StoreScreen(store: sampleStore()),
          stores: _LiveShop(stores.stream),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Open · closes 9:00 PM'), findsOneWidget);

      stores.add([sampleStore(paused: true)]);
      await tester.pumpAndSettle();
      expect(find.text('Not taking orders right now'), findsOneWidget);
      expect(find.text('Open · closes 9:00 PM'), findsNothing);
      await stores.close();
    });

    testWidgets('tapping the address opens maps at the pin', (tester) async {
      final device = await openStore(tester, sampleStore());
      await tester.tap(find.bySemanticsLabel('Directions to Drip & Co'));
      expect(device.maps, [
        (geo: (lat: 14.5995, lng: 120.9842), address: '12 Rizal St, Manila'),
      ]);
    });

    testWidgets('Call dials the store', (tester) async {
      final device = await openStore(tester, sampleStore());
      await tester.tap(find.widgetWithText(OutlinedButton, 'Call'));
      expect(device.calls, ['09171234567']);
    });

    testWidgets('no phone: no Call; no hours: no prep time', (tester) async {
      await openStore(
        tester,
        Store(
          'Drip & Co',
          'Drinks',
          storeTiles['royal']!,
          id: 'drip-and-co',
          address: '12 Rizal St, Manila',
        ),
      );
      expect(find.widgetWithText(OutlinedButton, 'Call'), findsNothing);
      expect(find.textContaining('Ready in about'), findsNothing);
      expect(find.text('12 Rizal St, Manila'), findsOneWidget);
    });
  });
}
