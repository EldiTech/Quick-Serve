import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/shell/app_shell.dart';
import 'package:quickserve/store_side/owner_repository.dart';
import 'package:quickserve/store_side/owner_store_cards.dart';
import 'package:quickserve/store_side/store_side_screen.dart';

import 'support/fake_accounts.dart';
import 'support/fake_orders.dart';
import 'support/fake_owners.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

/// [tab] of the app, signed in as Ana (user1abc), at Tue 15 Dec 2026,
/// 10:00 AM in Manila.
Future<void> _open(
  WidgetTester tester, {
  required FakeOwnerRepository owners,
  FakeOrderRepository? orders,
  AppTab tab = AppTab.account,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    testApp(
      home: AppShell(initialTab: tab),
      accounts: FakeAccountRepository.signedIn(),
      owners: owners,
      orders: orders,
      stores: FakeStoreRepository(stores: [sampleStore()]),
    ),
  );
  await tester.pumpAndSettle();
}

/// The invite ABCD2345 for Drip & Co, valid until [until].
FakeOwnerRepository _invited({DateTime? until}) => FakeOwnerRepository(
  invites: {
    'ABCD2345': (
      storeId: 'drip-and-co',
      expiresAt: until ?? DateTime.utc(2026, 12, 20),
      usedBy: null,
    ),
  },
);

Future<void> _tapText(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _link(WidgetTester tester, String code) async {
  await tester.enterText(find.widgetWithText(TextField, 'Store code'), code);
  await tester.tap(find.widgetWithText(FilledButton, 'Link store'));
  await tester.pumpAndSettle();
}

void main() {
  group('Linking a store', () {
    testWidgets('a good code links the store and Profile shows it', (
      tester,
    ) async {
      final owners = _invited();
      await _open(tester, owners: owners);
      await _tapText(tester, 'I run a store');
      expect(find.text('Link your store'), findsOneWidget);
      expect(find.text('Enter the code QuickServe gave you.'), findsOneWidget);

      await _link(tester, 'abcd-2345');
      expect(find.text('Linked to Drip & Co'), findsOneWidget);
      expect(find.text('Link your store'), findsNothing);
      expect(owners.storesByUid['user1abc'], ['drip-and-co']);
      expect(find.text('Open store screen'), findsOneWidget);
      expect(find.text('I run a store'), findsNothing);
    });

    testWidgets('a wrong code says so under the field', (tester) async {
      await _open(tester, owners: _invited());
      await _tapText(tester, 'I run a store');
      await _link(tester, 'ZZZZ2345');
      expect(find.text(wrongCodeMessage), findsOneWidget);
      expect(find.text('Link your store'), findsOneWidget);
    });

    testWidgets('an expired code says so', (tester) async {
      await _open(tester, owners: _invited(until: DateTime.utc(2026, 12, 14)));
      await _tapText(tester, 'I run a store');
      await _link(tester, 'ABCD 2345');
      expect(find.text(expiredCodeMessage), findsOneWidget);
    });
  });

  testWidgets('Open store screen shows the store and its three tabs', (
    tester,
  ) async {
    await _open(
      tester,
      owners: FakeOwnerRepository(
        storesByUid: {
          'user1abc': ['drip-and-co'],
        },
      ),
    );
    await _tapText(tester, 'Open store screen');
    expect(find.byType(StoreSideScreen), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Drip & Co'), findsOneWidget);
    for (final label in ['Orders', 'Menu', 'Settings']) {
      expect(
        find.descendant(
          of: find.byType(StoreSideScreen),
          matching: find.widgetWithText(NavigationDestination, label),
        ),
        findsOneWidget,
      );
    }
  });

  group('Home, for an owner', () {
    FakeOwnerRepository owner() => FakeOwnerRepository(
      storesByUid: {
        'user1abc': ['drip-and-co'],
      },
    );
    Finder inCards(Finder finder) =>
        find.descendant(of: find.byType(OwnerStoreCards), matching: finder);

    testWidgets('counts the new orders', (tester) async {
      await _open(
        tester,
        tab: AppTab.home,
        owners: owner(),
        orders: FakeOrderRepository()
          ..put('o1', sampleOrder(uid: 'customer9'))
          ..put('o2', sampleOrder(uid: 'customer9'))
          ..put(
            'o3',
            sampleOrder(
              uid: 'customer9',
              status: 'preparing',
              payment: {'state': 'received'},
            ),
          ),
      );
      expect(inCards(find.text('Drip & Co')), findsOneWidget);
      expect(inCards(find.text('2 new orders')), findsOneWidget);

      await tester.tap(inCards(find.text('Open store screen')));
      await tester.pumpAndSettle();
      expect(find.byType(StoreSideScreen), findsOneWidget);
    });

    testWidgets('one new order, and none', (tester) async {
      final orders = FakeOrderRepository()
        ..put('o1', sampleOrder(uid: 'customer9'));
      await _open(tester, tab: AppTab.home, owners: owner(), orders: orders);
      expect(inCards(find.text('1 new order')), findsOneWidget);

      orders.storeSets('o1', {'status': 'cancelled'});
      await tester.pumpAndSettle();
      expect(inCards(find.text('No new orders')), findsOneWidget);
    });

    testWidgets('a customer who runs no store sees no owner card', (
      tester,
    ) async {
      await _open(tester, tab: AppTab.home, owners: FakeOwnerRepository());
      expect(find.byType(OwnerStoreCards), findsOneWidget);
      expect(inCards(find.text('Open store screen')), findsNothing);
    });
  });
}
