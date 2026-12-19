import 'package:material_ui/material_ui.dart';
import 'package:quickserve/account/account.dart';
import 'package:quickserve/common/clock.dart';
import 'package:quickserve/device/device_services.dart';
import 'package:quickserve/notify/open_from_push.dart';
import 'package:quickserve/notify/push_service.dart';
import 'package:quickserve/order/cart.dart';
import 'package:quickserve/order/order_repository.dart';
import 'package:quickserve/store_side/owner_repository.dart';
import 'package:quickserve/stores/store_repository.dart';
import 'package:quickserve/theme/app_theme.dart';

import 'fake_accounts.dart';
import 'fake_device.dart';
import 'fake_orders.dart';
import 'fake_owners.dart';
import 'fake_push.dart';
import 'fake_stores.dart';

/// [home] inside every scope the app has, each a fake unless given, and a
/// clock stopped at [now] (default Tue 15 Dec 2026, 10:00 AM in Manila).
/// [reduceMotion] stands for a device set to show less motion.
Widget testApp({
  required Widget home,
  FakeAccountRepository? accounts,
  StoreRepository? stores,
  FakeOrderRepository? orders,
  FakeOwnerRepository? owners,
  FakeDeviceServices? device,
  PushService? push,
  CartStorage? cart,
  DateTime? now,
  bool reduceMotion = false,
}) => AccountScope(
  repository: accounts ?? FakeAccountRepository(),
  child: StoreScope(
    repository: stores ?? FakeStoreRepository(),
    child: CartScope(
      storage: cart ?? const NoCartStorage(),
      child: OrderScope(
        repository: orders ?? FakeOrderRepository(),
        child: OwnerScope(
          repository: owners ?? FakeOwnerRepository(),
          child: PushScope(
            push: push ?? FakePushService(),
            child: DeviceScope(
              device: device ?? FakeDeviceServices(),
              child: ClockScope(
                now: () => now ?? DateTime.utc(2026, 12, 15, 2, 0),
                tick: null,
                child: MaterialApp(
                  navigatorKey: appNavigatorKey,
                  theme: buildQuickServeTheme(),
                  home: home,
                  builder: reduceMotion
                      ? (context, child) => MediaQuery(
                          data: MediaQuery.of(context)
                              .copyWith(disableAnimations: true),
                          child: child!,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);
