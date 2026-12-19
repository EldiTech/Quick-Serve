import 'dart:async';
import 'dart:ui' show FragmentProgram;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'account/account.dart';
import 'account/firebase_account_repository.dart';
import 'common/clock.dart';
import 'device/device_services.dart';
import 'firebase_options.dart';
import 'order/cart.dart';
import 'notify/notifier.dart';
import 'notify/notifying_orders.dart';
import 'notify/open_from_push.dart';
import 'notify/phone_push.dart';
import 'notify/push_accounts.dart';
import 'notify/push_service.dart';
import 'order/order_repository.dart';
import 'store_side/owner_repository.dart';
import 'shell/app_shell.dart';
import 'splash/splash_screen.dart';
import 'stores/store_repository.dart';
import 'theme/app_theme.dart';
import 'theme/brand.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Brand.paper,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  _loadIconFont();
  unawaited(_loadInkSparkle());
  final (stores, accounts, orders, owners, push) = await _connect();
  runApp(
    QuickServeApp(
      stores: stores,
      accounts: accounts,
      cartStorage: PrefsCartStorage(),
      orders: orders,
      owners: owners,
      device: PhoneDeviceServices(),
      push: push,
    ),
  );
}

/// Loads the icon font now, behind the launch screen. Nothing before the
/// bottom bar shows an icon, so otherwise the font would load in the frame
/// that opens the app shell, holding up the hand-off to Home by about 15 ms.
void _loadIconFont() {
  const icon = Icons.home_outlined;
  TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
        ),
      ),
      textDirection: TextDirection.ltr,
    )
    ..layout()
    ..dispose();
}

/// The sparkle a button draws when tapped is a shader. Loaded here, it
/// compiles behind the splash instead of during the first tap ("Order
/// now"), which it would otherwise hold up by about 80 ms. Kept so the
/// engine's cache hands this same program to the buttons.
FragmentProgram? _inkSparkle;

Future<void> _loadInkSparkle() async {
  try {
    _inkSparkle ??= await FragmentProgram.fromAsset(
      'packages/material_ui/shaders/ink_sparkle.frag',
    );
  } catch (e) {
    debugPrint('Ink sparkle shader not preloaded: $e');
  }
}

/// Starts Firebase and returns the live stores, accounts, orders, owners and
/// notifications; on a platform Firebase isn't set up for, placeholder stores
/// and nothing else, so the app still runs.
Future<
  (
    StoreRepository,
    AccountRepository,
    OrderRepository,
    OwnerRepository,
    PushService,
  )
>
_connect() async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    final push = PhonePushService();
    return (
      FirestoreStoreRepository(),
      PushAwareAccounts(FirebaseAccountRepository(), push),
      NotifyingOrderRepository(
        FirestoreOrderRepository(),
        HttpNotifier(
          () async => FirebaseAuth.instance.currentUser?.getIdToken(),
        ),
      ),
      FirestoreOwnerRepository(),
      push,
    );
  } catch (e) {
    debugPrint('Firebase unavailable, running without it: $e');
    return (
      const PlaceholderStoreRepository(),
      const UnavailableAccountRepository(),
      const UnavailableOrderRepository(),
      const UnavailableOwnerRepository(),
      const NoPushService(),
    );
  }
}

class QuickServeApp extends StatelessWidget {
  const QuickServeApp({
    super.key,
    this.stores = const PlaceholderStoreRepository(),
    this.accounts = const UnavailableAccountRepository(),
    this.cartStorage = const NoCartStorage(),
    this.orders = const UnavailableOrderRepository(),
    this.owners = const UnavailableOwnerRepository(),
    this.device = const NoDeviceServices(),
    this.push = const NoPushService(),
  });

  /// Source of the store list for every screen.
  final StoreRepository stores;

  /// Who is signed in, and everything accounts can do.
  final AccountRepository accounts;

  /// Where the order being built is kept between launches.
  final CartStorage cartStorage;

  /// Where orders are sent.
  final OrderRepository orders;

  /// Which stores the signed-in person runs, and what they change there.
  final OwnerRepository owners;

  /// Maps, the dialer, Photos, the chime and the clipboard.
  final DeviceServices device;

  /// Order notifications on this phone.
  final PushService push;

  @override
  Widget build(BuildContext context) {
    return PushScope(
      push: push,
      child: DeviceScope(
        device: device,
        child: ClockScope(
          child: AccountScope(
            repository: accounts,
            child: StoreScope(
              repository: stores,
              child: CartScope(
                storage: cartStorage,
                child: OrderScope(
                  repository: orders,
                  child: OwnerScope(
                    repository: owners,
                    child: MaterialApp(
                      navigatorKey: appNavigatorKey,
                      title: 'QuickServe',
                      debugShowCheckedModeBanner: false,
                      theme: buildQuickServeTheme(),
                      // Paper behind every route, so page transitions fade
                      // through it rather than through black.
                      builder: (context, child) =>
                          ColoredBox(color: Brand.paper, child: child),
                      home: SplashScreen(nextBuilder: (_) => const AppShell()),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
