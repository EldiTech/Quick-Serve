import 'package:material_ui/material_ui.dart';

import '../orders/order_track_screen.dart';
import '../store_side/store_order_screen.dart';
import 'push_service.dart';

/// The app's navigator, so a tapped notification can open a screen from
/// outside the widget tree. Given to the `MaterialApp`.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'QuickServe',
);

/// Opens the order [tap] stands for: the customer's tracking screen, or the
/// store's order screen. [fallback] is the navigator to use when the app's
/// own isn't attached (a tree built without the key).
void openFromPush(PushTap tap, {NavigatorState? fallback}) {
  final navigator = appNavigatorKey.currentState ?? fallback;
  if (navigator == null) return;
  navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => tap.side == 'store'
          ? StoreOrderScreen(orderId: tap.orderId)
          : OrderTrackScreen(orderId: tap.orderId),
    ),
  );
}
