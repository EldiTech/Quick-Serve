// Renders the account screens to PNGs in design/screens/, with the real
// Nunito font and Material icons, for looking at the design without a
// phone. Not part of the test suite; run it with:
//
//   flutter test tool/screens_test.dart --update-goldens
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/about/about_page.dart';
import 'package:quickserve/account/account.dart';
import 'package:quickserve/account/account_sheets.dart';
import 'package:quickserve/auth/forgot_password_screen.dart';
import 'package:quickserve/auth/sign_up_screen.dart';
import 'package:quickserve/auth/welcome_screen.dart';
import 'package:quickserve/account/change_password_screen.dart';
import 'package:quickserve/chat/order_chat_screen.dart';
import 'package:quickserve/common/clock.dart';
import 'package:quickserve/order/cart.dart';
import 'package:quickserve/order/chat_message.dart';
import 'package:quickserve/order/checkout_screen.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/order/order_repository.dart';
import 'package:quickserve/orders/order_track_screen.dart';
import 'package:quickserve/shell/app_shell.dart';
import 'package:quickserve/store_side/side_parts.dart';
import 'package:quickserve/store_side/store_side_screen.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';
import 'package:quickserve/stores/store_repository.dart';
import 'package:quickserve/stores/store_screen.dart';
import 'package:quickserve/theme/app_theme.dart';
import 'package:quickserve/widgets/placeholders.dart';
import 'package:quickserve/widgets/plate_loader.dart';

import '../test/support/fake_accounts.dart';
import '../test/support/fake_orders.dart';
import '../test/support/fake_stores.dart';
import '../test/support/sample_orders.dart';

const _phone = Size(390, 844);

class _NoStores implements StoreRepository {
  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;
  @override
  Stream<List<Store>> watchStores() => Stream.value(const []);
  @override
  Stream<List<Product>> watchMenu(String storeId) => Stream.value(const []);
}

class _OneMenu implements StoreRepository {
  const _OneMenu(this.menu);
  final List<Product> menu;
  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;
  @override
  Stream<List<Store>> watchStores() => Stream.value(const []);
  @override
  Stream<List<Product>> watchMenu(String storeId) => Stream.value(menu);
}

Future<void> _loadFonts() async {
  final nunito = FontLoader('Nunito')..addFont(rootBundle.load('assets/fonts/Nunito.ttf'));
  await nunito.load();
  // flutter_tester lives in <flutter>/bin/cache/artifacts/engine/<platform>/.
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
  final icons = File('${artifacts.path}/material_fonts/materialicons-regular.otf');
  final loader = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
  await loader.load();
}

/// [home] in the app's theme, signed in or out as [repo] says. [stores],
/// [orders] and a clock stopped at [now] are put around it when given.
Future<void> _show(WidgetTester tester, AccountRepository repo, Widget home,
    {Size size = _phone, StoreRepository? stores, OrderRepository? orders, DateTime? now}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = size * 2;
  addTearDown(tester.view.reset);
  Widget app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildQuickServeTheme(),
    home: home,
  );
  if (now != null) app = ClockScope(now: () => now, tick: null, child: app);
  if (orders != null) app = OrderScope(repository: orders, child: app);
  if (stores != null) app = StoreScope(repository: stores, child: app);
  // A fresh start, so no state carries over from the screen shown before.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(AccountScope(repository: repo, child: app));
  await _settle(tester);
}

/// Decodes every image on screen, then lets animations finish.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pumpAndSettle();
}

Future<void> _shoot(String name) =>
    expectLater(find.byType(MaterialApp), matchesGoldenFile('../design/screens/$name.png'));

Finder _field(String label) => find.widgetWithText(TextFormField, label);

void main() {
  setUpAll(_loadFonts);

  testWidgets('store page with ordering terms', (tester) async {
    const west = Store('West Side', 'Food', [Color(0xFFEFA45A), Color(0xFFC9772C)],
        id: 'west-side',
        note: 'Reserve at least 1â€“3 days ahead. A 50% downpayment confirms the order. '
            'No cancellation, no refund.');
    const pax = [ProductSize('10â€“15 pax', 3100), ProductSize('20â€“25 pax', 6150)];
    await _show(
      tester,
      FakeAccountRepository(),
      StoreScope(
        repository: _OneMenu(const [
          Product(id: 'a', name: 'Package A', price: 3100, section: 'Packages', sizes: pax,
              description: 'Spaghetti â€¢ Buttered Chicken or Fried Chicken â€¢ Lumpiang Shanghai'),
          Product(id: 'f', name: 'Package F', price: 8800, section: 'Packages',
              sizes: [ProductSize('10â€“15 pax', 8800), ProductSize('20â€“25 pax', 15300)],
              description: 'Carbonara â€¢ Pork Hamonado (20â€“25 pax: Pork Hawaiian) â€¢ Chicken Sisig â€¢ '
                  'Beef Salpicao â€¢ Fish Fillet â€¢ Chopsuey con Lechon â€¢ Oreo or Chocolate Cheesecake 10"'),
        ]),
        child: const StoreScreen(store: west),
      ),
    );
    await _shoot('25_store_page_terms');
    await tester.tap(find.widgetWithText(OutlinedButton, 'View').last);
    await _settle(tester);
    await _shoot('26_package_view');
  });

  testWidgets('log in', (tester) async {
    await _show(tester, FakeAccountRepository(), const AppShell(initialTab: AppTab.account));
    await _shoot('01_log_in');

    await tester.enterText(_field('Email'), 'ana@example.com');
    await tester.enterText(_field('Password'), 'not-it');
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await _settle(tester);
    await _shoot('02_log_in_error');
  });

  testWidgets('create account', (tester) async {
    await _show(tester, FakeAccountRepository(), const SignUpScreen());
    await _shoot('03_create_account_blank');

    await tester.enterText(_field('Full name'), 'Ana Santos');
    await tester.enterText(_field('Email'), 'ana.santos@example.com');
    await tester.enterText(_field('Phone number'), '0917 123 4567');
    await tester.enterText(_field('Password'), 'adobo-2026');
    await _settle(tester);
    await _shoot('04_create_account_filled');
  });

  testWidgets('welcome', (tester) async {
    await _show(
        tester,
        FakeAccountRepository.signedIn(),
        const WelcomeScreen(
          user: AppUser(
              uid: 'u1abcdef', name: 'Ana Santos', email: 'ana.santos@example.com'),
        ));
    await _shoot('23_welcome');

    await _show(
        tester,
        FakeAccountRepository.signedIn(),
        const WelcomeScreen(
          user: AppUser(
              uid: 'u1abcdef', name: 'Ana Santos', email: 'ana.santos@example.com'),
        ),
        size: const Size(360, 640));
    await _shoot('24_welcome_small_phone');
  });

  testWidgets('forgot password', (tester) async {
    await _show(tester, FakeAccountRepository(),
        const ForgotPasswordScreen(initialEmail: 'ana@example.com'));
    await _shoot('05_forgot_password');
    await tester.tap(find.widgetWithText(FilledButton, 'Send link'));
    await _settle(tester);
    await _shoot('06_forgot_password_sent');
  });

  testWidgets('profile', (tester) async {
    final repo = FakeAccountRepository.signedIn(verified: false);
    await _show(tester, repo, const AppShell(initialTab: AppTab.account),
        size: const Size(390, 1180));
    await _shoot('07_profile');

    await tester.tap(find.text('Add a phone number'));
    await _settle(tester);
    await _shoot('08_profile_edit_phone');
  });

  testWidgets('profile actions', (tester) async {
    await _show(tester, FakeAccountRepository.signedIn(), const ChangePasswordScreen());
    await tester.enterText(_field('Current password'), 'secret-pass');
    await tester.enterText(_field('New password'), 'Sinigang-2026!');
    await _settle(tester);
    await _shoot('09_change_password');

    await _show(tester, FakeAccountRepository.signedIn(),
        Builder(builder: (context) => const Scaffold(body: DeleteAccountDialog())));
    await _shoot('10_delete_account');
  });

  testWidgets('signed in around the app', (tester) async {
    final repo = FakeAccountRepository.signedIn(verified: false);
    await _show(tester, repo, const AppShell());
    await _shoot('11_home_signed_in');
  });

  testWidgets('stores with nothing to list', (tester) async {
    await _show(
        tester,
        FakeAccountRepository(),
        StoreScope(
          repository: _NoStores(),
          child: const AppShell(initialTab: AppTab.stores),
        ));
    await _shoot('13_stores_empty');
  });

  testWidgets('home as a guest with no stores', (tester) async {
    await _show(
        tester,
        FakeAccountRepository(),
        StoreScope(repository: _NoStores(), child: const AppShell()));
    await _shoot('14_home_guest_empty');
  });

  testWidgets('profile with a confirmed email', (tester) async {
    await _show(tester, FakeAccountRepository.signedIn(),
        const AppShell(initialTab: AppTab.account));
    await _shoot('16_profile_verified');
  });

  testWidgets('stores', (tester) async {
    await _show(tester, FakeAccountRepository(), const AppShell(initialTab: AppTab.stores));
    await _shoot('17_stores');
  });

  testWidgets('about', (tester) async {
    await _show(tester, FakeAccountRepository(), const AboutPage());
    await _shoot('15_about');
  });

  // Each waits until its loop stops at the loading cap, the bones still showing.
  testWidgets('loading screens', (tester) async {
    final held = HeldStoreRepository();
    addTearDown(() async {
      await held.stores.close();
      await held.menu.close();
    });
    await _show(tester, FakeAccountRepository(), const AppShell(initialTab: AppTab.stores),
        stores: held);
    await _shoot('27_stores_loading');

    await _show(tester, FakeAccountRepository(), StoreScreen(store: sampleStore()),
        stores: held, now: DateTime.utc(2026, 12, 15, 2, 0));
    await _shoot('28_menu_loading');

    await _show(tester, FakeAccountRepository(),
        const Scaffold(body: SideLoading(text: 'Loading orders…', placeholder: OrderRowsSkeleton())));
    await _shoot('29_orders_loading');

    await _show(tester, FakeAccountRepository(),
        const Scaffold(body: WaitingState(text: 'Loading your order…')));
    await _shoot('30_order_loading');
  });

  testWidgets('drawings and motion', (tester) async {
    // Tue 15 Dec 2026, 10:00 AM in Manila.
    final now = DateTime.utc(2026, 12, 15, 2, 0);
    FakeStoreRepository oneStore() => FakeStoreRepository(stores: [sampleStore()]);

    await _show(tester, FakeAccountRepository.signedIn(), const AppShell(),
        stores: oneStore(), orders: FakeOrderRepository(), now: now);
    await _shoot('31_home_scene');

    await _show(tester, FakeAccountRepository.signedIn(), const AppShell(initialTab: AppTab.orders),
        stores: oneStore(), orders: FakeOrderRepository(), now: now);
    await _shoot('32_orders_empty');

    await _show(tester, FakeAccountRepository(), const StoreSideScreen(storeId: 'drip-and-co'),
        stores: oneStore(), orders: FakeOrderRepository(), now: now);
    await _shoot('33_board_empty');

    final busy = FakeOrderRepository()
      ..put('o1', sampleOrder(payment: {'state': 'checking', 'ref': '1234567890123'}))
      ..put('o2', sampleOrder(status: 'confirmed', payment: {'state': 'received'}))
      ..put('o3', sampleOrder(status: 'ready', payment: {'state': 'received'}));
    await _show(tester, FakeAccountRepository(), const StoreSideScreen(storeId: 'drip-and-co'),
        stores: oneStore(), orders: busy, now: now);
    await _shoot('34_board_busy');

    // Caught as the order turns Ready, 400 ms in: the new words settled, the
    // ring and the sparkles on their way out.
    final track = FakeOrderRepository()
      ..put('o1', sampleOrder(status: 'preparing', payment: {'state': 'received'}));
    await _show(tester, FakeAccountRepository.signedIn(), const OrderTrackScreen(orderId: 'o1'),
        stores: oneStore(), orders: track, now: now);
    track.put('o1', sampleOrder(status: 'ready', payment: {'state': 'received'}));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _shoot('35_order_ready');

    // Scrolled to the end: the street comes after everything, the guest's
    // card included, and scrolls with it.
    await _show(tester, FakeAccountRepository(), const AppShell(),
        size: const Size(360, 640), stores: oneStore(), orders: FakeOrderRepository(), now: now);
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -2000));
    await _settle(tester);
    await _shoot('36_home_small_phone');
  });

  testWidgets('the order chat', (tester) async {
    // Tue 15 Dec 2026, 10:00 AM in Manila.
    final now = DateTime.utc(2026, 12, 15, 2, 0);
    FakeStoreRepository oneStore() => FakeStoreRepository(stores: [sampleStore()]);

    /// o1 (Ana's, from Drip & Co, paid) at [status], with three messages
    /// written between 9:41 and 9:52 AM.
    FakeOrderRepository talked(String status) {
      final orders = FakeOrderRepository()
        ..put('o1', sampleOrder(status: 'preparing', payment: {'state': 'received'}));
      orders
        ..clock = (() => DateTime.utc(2026, 12, 15, 1, 41))
        ..otherSideSends('o1', ChatSide.customer, 'Hi! Can the latte have less ice?')
        ..clock = (() => DateTime.utc(2026, 12, 15, 1, 43))
        ..otherSideSends('o1', ChatSide.store, 'Sure, less ice it is. It will be ready by 2:30.')
        ..clock = (() => DateTime.utc(2026, 12, 15, 1, 52))
        ..otherSideSends('o1', ChatSide.customer, 'Thank you!');
      if (status != 'preparing') orders.storeSets('o1', {'status': status});
      return orders;
    }

    // The narrowest phone, with a quick reply on its way.
    final customer = talked('preparing');
    await _show(tester, FakeAccountRepository.signedIn(),
        const OrderChatScreen(orderId: 'o1', side: ChatSide.customer),
        size: const Size(360, 740), orders: customer, now: now);
    customer.sendHold = Completer<void>();
    await tester.tap(find.text('On my way'));
    await tester.pump();
    await _shoot('42_chat_customer');

    await _show(tester, FakeAccountRepository.signedIn(),
        const OrderChatScreen(orderId: 'o1', side: ChatSide.store),
        orders: talked('pickedUp'), now: now);
    await _shoot('43_chat_store_closed');

    // The store's side open on the narrowest phone: its longest quick reply
    // wraps to a second line rather than running off the edge.
    await _show(tester, FakeAccountRepository.signedIn(),
        const OrderChatScreen(orderId: 'o1', side: ChatSide.store),
        size: const Size(360, 740), orders: talked('preparing'), now: now);
    await _shoot('46_chat_store_open');

    final unread = FakeOrderRepository()
      ..put('o1', sampleOrder(status: 'confirmed', payment: {'state': 'received'},
          chat: {'count': 2, 'storeUnread': 2}))
      ..put('o2', sampleOrder(payment: {'state': 'checking', 'ref': '1234567890123'}));
    await _show(tester, FakeAccountRepository(), const StoreSideScreen(storeId: 'drip-and-co'),
        stores: oneStore(), orders: unread, now: now);
    await _shoot('44_board_unread');

    // Tall enough to show the store's card, where the chat button sits.
    final waiting = FakeOrderRepository()
      ..put('o1', sampleOrder(status: 'preparing', payment: {'state': 'received'},
          chat: {'count': 3, 'customerUnread': 2}));
    await _show(tester, FakeAccountRepository.signedIn(), const OrderTrackScreen(orderId: 'o1'),
        size: const Size(390, 1500), stores: oneStore(), orders: waiting, now: now);
    await _shoot('45_order_chat_button');
  });

  testWidgets('orders switch and the confirm-email message', (tester) async {
    final now = DateTime.utc(2026, 12, 15, 2, 0);
    final orders = FakeOrderRepository()
      ..put('o1', sampleOrder(status: 'preparing', payment: {'state': 'received'}))
      ..put('o2', sampleOrder())
      ..put('o3', sampleOrder(
          status: 'pickedUp', payment: {'state': 'received'}, createdAt: DateTime.utc(2026, 12, 14)))
      ..put('o4', sampleOrder(status: 'cancelled', createdAt: DateTime.utc(2026, 12, 13)));
    final stores = FakeStoreRepository(stores: [sampleStore()]);
    await _show(tester, FakeAccountRepository.signedIn(), const AppShell(initialTab: AppTab.orders),
        stores: stores, orders: orders, now: now);
    await _shoot('37_orders_current');

    await tester.tap(find.text('Past · 2'));
    await _settle(tester);
    await _shoot('38_orders_past');

    // Past only, then Current picked: nothing on the way.
    await _show(tester, FakeAccountRepository.signedIn(), const AppShell(initialTab: AppTab.orders),
        stores: stores, orders: FakeOrderRepository()..put('o3', sampleOrder(status: 'pickedUp')), now: now);
    await tester.tap(find.text('Current'));
    await _settle(tester);
    await _shoot('39_orders_none_current');

    final cart = MemoryCartStorage()
      ..saved = jsonEncode(const OrderDraft(
        storeId: 'drip-and-co',
        storeName: 'Drip & Co',
        lines: [OrderLine(id: 'a', productId: 'latte', name: 'Iced Latte', basePrice: 98)],
      ).toJson());
    await _show(
      tester,
      FakeAccountRepository.signedIn(phone: '09171234567', verified: false),
      CartScope(
        storage: cart,
        child: Builder(builder: (_) => CheckoutScreen(store: sampleStore(), now: () => now)),
      ),
      stores: FakeStoreRepository(stores: [sampleStore()], menus: {
        'drip-and-co': [const Product(id: 'latte', name: 'Iced Latte', price: 98)],
      }),
      orders: FakeOrderRepository(),
      now: now,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Place order · ₱98'));
    await _settle(tester);
    await _shoot('40_checkout_confirm_email');

    // Opening a store with the email not yet confirmed.
    await _show(
      tester,
      FakeAccountRepository.signedIn(verified: false),
      StoreScreen(store: sampleStore()),
      stores: FakeStoreRepository(stores: [sampleStore()], menus: {
        'drip-and-co': [const Product(id: 'latte', name: 'Iced Latte', price: 98)],
      }),
      orders: FakeOrderRepository(),
      now: now,
    );
    await _shoot('41_store_confirm_email');
  });
}
