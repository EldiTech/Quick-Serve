import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/device/device_services.dart';
import 'package:quickserve/order/order_repository.dart';
import 'package:quickserve/store_side/owner_repository.dart';
import 'package:quickserve/store_side/store_side_screen.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';

import 'support/fake_device.dart';
import 'support/fake_owners.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

const _menu = [
  Product(
    id: 'latte',
    name: 'Iced Latte',
    price: 98,
    section: 'Coffee',
    order: 1,
  ),
  Product(id: 'mocha', name: 'Mocha', price: 110, section: 'Coffee', order: 2),
  Product(
    id: 'rice',
    name: 'Chicken Rice',
    price: 88,
    section: 'Meals',
    order: 3,
    available: false,
  ),
];

/// Drip & Co's store screen, on [tab] ('Menu' or 'Settings').
Future<void> _openTab(
  WidgetTester tester,
  String tab, {
  required FakeOwnerRepository owners,
  Store? store,
  FakeDeviceServices? device,
  List<Product> menu = _menu,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    testApp(
      home: const StoreSideScreen(storeId: 'drip-and-co'),
      owners: owners,
      device: device,
      stores: FakeStoreRepository(
        stores: [store ?? sampleStore()],
        menus: {'drip-and-co': menu},
        images: {'drip-and-co/qr1': tinyJpeg()},
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)),
  );
  await tester.pumpAndSettle();
}

/// A section heading, as screen readers find it.
Finder _heading(String text) => find.ancestor(
  of: find.text(text),
  matching: find.byWidgetPredicate(
    (w) => w is Semantics && (w.properties.header ?? false),
  ),
);

Finder _switch(String title) => find.widgetWithText(SwitchListTile, title);

bool _isOn(WidgetTester tester, String title) =>
    tester.widget<SwitchListTile>(_switch(title)).value;

Finder _field(String label) => find.widgetWithText(TextField, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) =>
    _tap(tester, find.widgetWithText(FilledButton, 'Save GCash details'));

void main() {
  group('The menu', () {
    testWidgets('products are grouped by section, in menu order', (
      tester,
    ) async {
      await _openTab(tester, 'Menu', owners: FakeOwnerRepository());

      final sequence = [
        _heading('Coffee'),
        _switch('Iced Latte'),
        _switch('Mocha'),
        _heading('Meals'),
        _switch('Chicken Rice'),
      ];
      for (final part in sequence) {
        expect(part, findsOneWidget);
      }
      for (var i = 1; i < sequence.length; i++) {
        expect(
          tester.getTopLeft(sequence[i - 1]).dy,
          lessThan(tester.getTopLeft(sequence[i]).dy),
        );
      }
      expect(find.text('Available'), findsNWidgets(3));
      expect(_isOn(tester, 'Iced Latte'), isTrue);
      expect(_isOn(tester, 'Chicken Rice'), isFalse);
    });

    testWidgets('a long menu comes in pages of 20', (tester) async {
      await _openTab(
        tester,
        'Menu',
        owners: FakeOwnerRepository(),
        menu: [
          for (var i = 1; i <= 25; i++)
            Product(
              id: 'p$i',
              name: 'Item ${i.toString().padLeft(2, '0')}',
              price: 50,
              section: i <= 18 ? 'Coffee' : 'Meals',
              order: i,
            ),
        ],
      );

      expect(_switch('Item 01'), findsOneWidget);
      expect(_switch('Item 20'), findsOneWidget);
      expect(_switch('Item 21'), findsNothing);
      expect(find.textContaining('Showing 1–20 of 25'), findsOneWidget);

      await _tap(tester, find.byTooltip('Next page'));
      expect(_switch('Item 21'), findsOneWidget);
      expect(_switch('Item 01'), findsNothing);
      // Meals runs over the break: its heading is on both pages.
      expect(_heading('Meals'), findsOneWidget);
      expect(_heading('Coffee'), findsNothing);
      expect(find.textContaining('Showing 21–25 of 25'), findsOneWidget);
    });

    testWidgets('a short menu has no page controls', (tester) async {
      await _openTab(tester, 'Menu', owners: FakeOwnerRepository());
      expect(find.byTooltip('Next page'), findsNothing);
    });

    testWidgets('switching Iced Latte off saves it as sold out', (
      tester,
    ) async {
      final owners = FakeOwnerRepository();
      await _openTab(tester, 'Menu', owners: owners);

      await _tap(tester, _switch('Iced Latte'));
      expect(owners.availability['drip-and-co/latte'], isFalse);
      expect(_isOn(tester, 'Iced Latte'), isFalse);
    });

    testWidgets('a switch that fails to save flips back and says so', (
      tester,
    ) async {
      final owners = FakeOwnerRepository();
      await _openTab(tester, 'Menu', owners: owners);

      owners.failNext = true;
      await _tap(tester, _switch('Iced Latte'));
      expect(find.text(notSavedMessage), findsOneWidget);
      expect(_isOn(tester, 'Iced Latte'), isTrue);
      expect(owners.availability, isEmpty);
    });
  });

  group('Pause orders', () {
    testWidgets('the switch pauses the store, and says what it does', (
      tester,
    ) async {
      final owners = FakeOwnerRepository(qrByStore: {'drip-and-co': 'qr1'});
      await _openTab(tester, 'Settings', owners: owners);
      expect(
        find.text('New orders are turned away until you switch this off.'),
        findsOneWidget,
      );
      expect(_isOn(tester, 'Pause orders'), isFalse);

      await _tap(tester, _switch('Pause orders'));
      expect(owners.paused['drip-and-co'], isTrue);
      expect(_isOn(tester, 'Pause orders'), isTrue);
    });

    testWidgets('a pause that fails to save flips back and says so', (
      tester,
    ) async {
      final owners = FakeOwnerRepository(qrByStore: {'drip-and-co': 'qr1'});
      await _openTab(tester, 'Settings', owners: owners);

      owners.failNext = true;
      await _tap(tester, _switch('Pause orders'));
      expect(find.text(notSavedMessage), findsOneWidget);
      expect(_isOn(tester, 'Pause orders'), isFalse);
      expect(owners.paused, isEmpty);
    });
  });

  group('GCash, the first time', () {
    testWidgets('saving without a QR asks for one', (tester) async {
      final owners = FakeOwnerRepository();
      await _openTab(
        tester,
        'Settings',
        owners: owners,
        store: sampleStore(gcash: false),
      );
      expect(find.text('No QR yet'), findsOneWidget);

      await tester.enterText(_field('GCash number'), '09171234567');
      await tester.enterText(_field('Name on GCash'), 'Juan D.');
      await _save(tester);
      expect(find.text(chooseQrMessage), findsOneWidget);
      expect(owners.gcash, isEmpty);
    });

    testWidgets('with a QR, a number and a name, it saves', (tester) async {
      final owners = FakeOwnerRepository();
      final device = FakeDeviceServices()
        ..nextPick = PickedImage(tinyJpeg(), 4, 4);
      await _openTab(
        tester,
        'Settings',
        owners: owners,
        device: device,
        store: sampleStore(gcash: false),
      );

      await _tap(
        tester,
        find.widgetWithText(OutlinedButton, 'Choose QR picture'),
      );
      expect(find.text('No QR yet'), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      await tester.enterText(_field('GCash number'), '09171234567');
      await tester.enterText(_field('Name on GCash'), 'Juan D.');
      await _save(tester);

      final saved = owners.gcash.single;
      expect(saved.storeId, 'drip-and-co');
      expect(saved.qr, isNotNull);
      expect(saved.number, '09171234567');
      expect(saved.name, 'Juan D.');
      expect(saved.storeName, 'Drip & Co');
      expect(find.text('GCash details saved'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Change QR picture'),
        findsOneWidget,
      );
    });

    testWidgets('a short number or no name says so, and nothing is saved', (
      tester,
    ) async {
      final owners = FakeOwnerRepository();
      final device = FakeDeviceServices()
        ..nextPick = PickedImage(tinyJpeg(), 4, 4);
      await _openTab(
        tester,
        'Settings',
        owners: owners,
        device: device,
        store: sampleStore(gcash: false),
      );
      await _tap(
        tester,
        find.widgetWithText(OutlinedButton, 'Choose QR picture'),
      );

      await tester.enterText(_field('GCash number'), '0917123');
      await _save(tester);
      expect(
        find.text('Enter the 11-digit GCash number, starting with 09'),
        findsOneWidget,
      );
      expect(
        find.text('Enter the name GCash shows (up to 60 characters)'),
        findsOneWidget,
      );
      expect(owners.gcash, isEmpty);
    });

    testWidgets('a picture too big to use says so', (tester) async {
      final device = FakeDeviceServices()..pickTooBig = true;
      await _openTab(
        tester,
        'Settings',
        owners: FakeOwnerRepository(),
        device: device,
        store: sampleStore(gcash: false),
      );
      await _tap(
        tester,
        find.widgetWithText(OutlinedButton, 'Choose QR picture'),
      );
      expect(find.text(pictureTooBigMessage), findsOneWidget);
      expect(find.text('No QR yet'), findsOneWidget);
    });
  });

  group('GCash already set', () {
    testWidgets('it shows the QR and details; changing the name keeps the QR', (
      tester,
    ) async {
      final owners = FakeOwnerRepository(qrByStore: {'drip-and-co': 'qr1'});
      await _openTab(tester, 'Settings', owners: owners);
      expect(find.byType(Image), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Change QR picture'),
        findsOneWidget,
      );
      expect(find.text('09171234567'), findsOneWidget);
      expect(find.text('Juan D.'), findsOneWidget);

      await tester.enterText(_field('Name on GCash'), 'Juan Dela Cruz');
      await _save(tester);
      final saved = owners.gcash.single;
      expect(saved.qr, isNull);
      expect(saved.number, '09171234567');
      expect(saved.name, 'Juan Dela Cruz');
      expect(find.text('GCash details saved'), findsOneWidget);
    });

    testWidgets('a save that fails says so under the button', (tester) async {
      final owners = FakeOwnerRepository(qrByStore: {'drip-and-co': 'qr1'})
        ..failNext = true;
      await _openTab(tester, 'Settings', owners: owners);

      await _save(tester);
      expect(find.text(notSavedMessage), findsOneWidget);
      expect(owners.gcash, isEmpty);
      expect(find.text('GCash details saved'), findsNothing);
    });
  });
}
