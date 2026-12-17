import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_screen.dart';

import 'support/fake_accounts.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

const _title = 'Confirm your email to order';

/// Opens Drip & Co from a button, as a store card does, signed in as
/// [accounts].
Future<void> _openStore(
  WidgetTester tester,
  FakeAccountRepository accounts,
) async {
  final store = sampleStore();
  await tester.pumpWidget(
    testApp(
      accounts: accounts,
      stores: FakeStoreRepository(
        stores: [store],
        menus: {
          'drip-and-co': [const Product(id: 'latte', name: 'Iced Latte', price: 98)],
        },
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => StoreScreen(store: store)),
            ),
            child: const Text('Open store'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open store'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an unconfirmed email: opening a store says to confirm it; '
      'OK leaves the menu open', (tester) async {
    await _openStore(tester, FakeAccountRepository.signedIn(verified: false));
    expect(find.text(_title), findsOneWidget);
    expect(find.textContaining('ana@example.com'), findsOneWidget);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(find.byType(StoreScreen), findsOneWidget);
    expect(find.text('Iced Latte'), findsOneWidget);
  });

  testWidgets('Resend link sends a new one and says where', (tester) async {
    final accounts = FakeAccountRepository.signedIn(verified: false);
    await _openStore(tester, accounts);
    await tester.tap(find.text('Resend link'));
    await tester.pumpAndSettle();
    expect(accounts.verificationLinksSent, 1);
    expect(find.text('Link sent to ana@example.com.'), findsOneWidget);
  });

  testWidgets('confirmed in another window: no message', (tester) async {
    final accounts = FakeAccountRepository.signedIn(verified: false)
      ..confirmEmailElsewhere('ana@example.com');
    await _openStore(tester, accounts);
    expect(find.text(_title), findsNothing);
  });

  testWidgets('a confirmed email: no message', (tester) async {
    await _openStore(tester, FakeAccountRepository.signedIn());
    expect(find.text(_title), findsNothing);
  });

  testWidgets('a guest: no message (Place order asks them to log in)', (
    tester,
  ) async {
    await _openStore(tester, FakeAccountRepository());
    expect(find.text(_title), findsNothing);
  });
}
