import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/common/clock.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';
import 'package:quickserve/stores/store_repository.dart';
import 'package:quickserve/stores/stores_screen.dart';
import 'package:quickserve/theme/app_theme.dart';
import 'package:quickserve/widgets/placeholders.dart';
import 'package:quickserve/widgets/store_card.dart';

import 'support/sample_orders.dart';

class _FakeStores implements StoreRepository {
  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;

  _FakeStores(this.stream);
  final Stream<List<Store>> stream;
  @override
  Stream<List<Store>> watchStores() => stream;
  @override
  Stream<List<Product>> watchMenu(String storeId) => Stream.value(const []);
}

/// Stores plus one menu for whichever store is opened.
class _MenuStores implements StoreRepository {
  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;

  _MenuStores(this.stores, this.menu);
  final List<Store> stores;
  final List<Product> menu;
  @override
  Stream<List<Store>> watchStores() => Stream.value(stores);
  @override
  Stream<List<Product>> watchMenu(String storeId) => Stream.value(menu);
}

/// Counts how often the stores are asked for; answers with [next].
class _CountingStores implements StoreRepository {
  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;

  int asked = 0;
  List<Store> next = const [];
  @override
  Stream<List<Store>> watchStores() {
    asked++;
    return Stream.value(next);
  }

  @override
  Stream<List<Product>> watchMenu(String storeId) => Stream.value(const []);
}

Widget _app(StoreRepository repo) => StoreScope(
  repository: repo,
  child: MaterialApp(
    theme: buildQuickServeTheme(),
    home: const Scaffold(body: StoresScreen()),
  ),
);

void main() {
  group('Store.fromMap', () {
    test('reads a full document', () {
      final s = Store.fromMap('abc', {
        'name': 'Kape Corner',
        'category': 'Drinks',
        'tile': 'bun',
        'order': 3,
      });
      expect(s.id, 'abc');
      expect(s.name, 'Kape Corner');
      expect(s.category, 'Drinks');
      expect(s.colors, storeTiles['bun']);
      expect(s.order, 3);
      expect(s.badge, 'K');
    });

    test('survives a half-filled document', () {
      final s = Store.fromMap('x', {'tile': 'no-such-tile', 'order': 'two'});
      expect(s.name, 'Unnamed store');
      expect(s.category, '');
      expect(s.colors, storeTiles['royal']);
      expect(s.order, 0);
    });

    test('numbered names keep their number on the tile', () {
      expect(Store.fromMap('x', {'name': 'Store 12'}).badge, '12');
    });
  });

  group('stores with Food and Beverages', () {
    final both = Store.fromMap('drip', {
      'name': 'Drip & Co',
      'category': 'Food and Beverages',
      'categories': ['Food', ' Beverages ', 'Food', 7, ''],
      'sectionCategories': {
        'Silog Meals': 'Food',
        'Tiramisu': 'Beverages',
        'Toppings': 'Beverages',
        'Food extras': 'Food',
        'Odd': 3,
      },
      'addons': [
        {'group': 'Toppings', 'name': 'Pearls', 'price': 10},
        {'group': 'Food extras', 'name': 'Egg', 'price': 15},
        {'group': 'Misc', 'name': 'Napkin', 'price': 0},
      ],
    });

    test('reads the categories and which category each part belongs to', () {
      expect(both.categories, ['Food', 'Beverages']);
      expect(both.sectionCategories, {
        'Silog Meals': 'Food',
        'Tiramisu': 'Beverages',
        'Toppings': 'Beverages',
        'Food extras': 'Food',
      });
      expect(Store.fromMap('x', {'name': 'Old'}).categories, isEmpty);
    });

    test('a category view keeps only its own parts', () {
      final food = both.forCategory('Food');
      expect(food.shows('Silog Meals'), isTrue);
      expect(food.shows('Tiramisu'), isFalse);
      expect(
        food.shows('Not sorted yet'),
        isTrue,
      ); // unsorted parts show on both
      expect(
        both.shows('Tiramisu'),
        isTrue,
      ); // the store as a whole shows everything
      expect(food.addons.map((a) => a.name), ['Egg', 'Napkin']);
      expect(both.forCategory('Beverages').addons.map((a) => a.name), [
        'Pearls',
        'Napkin',
      ]);
    });
  });

  testWidgets(
    'a Food and Beverages store is one card, and its page filters by Food, Beverages and Add-ons',
    (tester) async {
      final drip = Store.fromMap('drip', {
        'name': 'Drip & Co',
        'category': 'Food and Beverages',
        'categories': ['Food', 'Beverages'],
        'sectionCategories': {'Silog Meals': 'Food', 'Tiramisu': 'Beverages'},
        'addons': [
          {'group': 'Toppings', 'name': 'Pearls', 'price': 10},
        ],
      });
      final repo = _MenuStores(
        [drip],
        const [
          Product(id: '1', name: 'Tapsilog', price: 89, section: 'Silog Meals'),
          Product(
            id: '2',
            name: 'Tiramisu Matcha',
            price: 98,
            section: 'Tiramisu',
          ),
        ],
      );
      await tester.pumpWidget(_app(repo));
      await tester.pumpAndSettle();

      expect(find.byType(StoreCard), findsOneWidget);
      expect(find.text('Drip & Co'), findsOneWidget);
      expect(find.text('Food and Beverages'), findsOneWidget);

      await tester.tap(find.byType(StoreCard));
      await tester.pumpAndSettle();
      // Opens on Food: the Food filter first, then Beverages and Add-ons.
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Beverages'), findsOneWidget);
      expect(find.text('Add-ons (1)'), findsOneWidget);
      expect(find.text('Products'), findsNothing);
      expect(find.text('Tapsilog'), findsOneWidget);
      expect(find.text('Tiramisu Matcha'), findsNothing);

      await tester.tap(find.text('Beverages'));
      await tester.pumpAndSettle();
      expect(find.text('Tiramisu Matcha'), findsOneWidget);
      expect(find.text('Tapsilog'), findsNothing);

      await tester.tap(find.text('Add-ons (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Pearls'), findsOneWidget);
      expect(find.text('Tiramisu Matcha'), findsNothing);
    },
  );

  group('a store card says when the store is open', () {
    Future<void> showCard(WidgetTester tester, Store store) =>
        tester.pumpWidget(
          MaterialApp(
            theme: buildQuickServeTheme(),
            home: ClockScope(
              now: () =>
                  DateTime.utc(2026, 12, 15, 2, 0), // Tue 10:00 in Manila
              tick: null,
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 200,
                    height: 280,
                    child: StoreCard(store: store),
                  ),
                ),
              ),
            ),
          ),
        );

    testWidgets('open now', (tester) async {
      await showCard(tester, sampleStore());
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Closes 9:00 PM'), findsOneWidget);
    });

    testWidgets('closed today, opens a later day', (tester) async {
      // Only open Wednesdays, 10:00 AM to 8:00 PM.
      await showCard(
        tester,
        Store(
          'Papa',
          'Food',
          storeTiles['royal']!,
          id: 'papa',
          hours: const {3: OpenHours(600, 1200)},
        ),
      );
      expect(find.text('Closed'), findsOneWidget);
      expect(find.text('Opens Wed 10:00 AM'), findsOneWidget);
    });

    testWidgets('paused', (tester) async {
      await showCard(tester, sampleStore(paused: true));
      expect(find.text('Paused'), findsOneWidget);
      expect(find.text('Not taking orders'), findsOneWidget);
    });

    testWidgets('no hours: nothing about opening', (tester) async {
      await showCard(tester, sampleStore(hours: false));
      expect(find.textContaining('Open'), findsNothing);
      expect(find.textContaining('Closed'), findsNothing);
    });
  });

  testWidgets('Stores tab shows what the repository sends', (tester) async {
    final stores = StreamController<List<Store>>();
    addTearDown(stores.close);
    await tester.pumpWidget(_app(_FakeStores(stores.stream)));

    // Waiting for the first snapshot.
    expect(find.byType(StoresPageSkeleton), findsOneWidget);

    stores.add([
      Store.fromMap('a', {'name': 'Alpha', 'category': 'Food', 'order': 1}),
      Store.fromMap('b', {'name': 'Beta', 'category': 'Drinks', 'order': 2}),
    ]);
    await tester.pumpAndSettle();
    expect(find.byType(StoreCard), findsNWidgets(2));
    expect(find.text('2 stores available'), findsOneWidget);

    // A live update re-renders the list.
    stores.add([
      Store.fromMap('a', {'name': 'Alpha'}),
    ]);
    await tester.pumpAndSettle();
    expect(find.byType(StoreCard), findsOneWidget);
    expect(find.text('1 store available'), findsOneWidget);
  });

  testWidgets('Stores tab says so when there are no stores', (tester) async {
    await tester.pumpWidget(_app(_FakeStores(Stream.value(const []))));
    await tester.pumpAndSettle();
    expect(find.text('No stores yet.'), findsOneWidget);
  });

  testWidgets('Stores tab shows an error when loading fails', (tester) async {
    await tester.pumpWidget(
      _app(_FakeStores(Stream.error(Exception('permission-denied')))),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't load stores"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('Refresh asks for the stores again', (tester) async {
    final repo = _CountingStores();
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    expect(find.text('No stores yet.'), findsOneWidget);
    expect(repo.asked, 1);

    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(repo.asked, 2);

    // Stores arriving later replace the empty screen.
    repo.next = [
      Store.fromMap('a', {'name': 'Alpha'}),
    ];
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(find.byType(StoreCard), findsOneWidget);
    expect(find.text('No stores yet.'), findsNothing);
  });
}
