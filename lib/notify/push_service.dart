import 'package:material_ui/material_ui.dart';

import '../account/account.dart';

/// Whether the phone lets QuickServe show notifications.
enum PushPermission {
  granted,

  /// Asked, and the answer was no (or it was switched off in Settings).
  denied,

  /// Never asked, so a prompt is still possible.
  notAsked,
}

/// A tap on an order notification: which order, whose store, and which side
/// of it the message was for.
@immutable
class PushTap {
  const PushTap({
    required this.orderId,
    required this.storeId,
    required this.side,
  });

  final String orderId;
  final String storeId;

  /// `'store'` or `'customer'`.
  final String side;

  /// The tap that [data] (a message's data) stands for; null when it isn't
  /// an order notification.
  static PushTap? fromData(Map<String, dynamic>? data) {
    if (data == null) return null;
    final orderId = data['orderId'];
    final storeId = data['storeId'];
    final side = data['side'];
    if (orderId is! String || orderId.isEmpty) return null;
    if (storeId is! String || storeId.isEmpty) return null;
    if (side != 'store' && side != 'customer') return null;
    return PushTap(orderId: orderId, storeId: storeId, side: side);
  }

  @override
  bool operator ==(Object other) =>
      other is PushTap &&
      other.orderId == orderId &&
      other.storeId == storeId &&
      other.side == side;

  @override
  int get hashCode => Object.hash(orderId, storeId, side);

  @override
  String toString() => 'PushTap($side, order $orderId, store $storeId)';
}

/// What the person is looking at, so a notification about it isn't shown on
/// top of it. Screens set these while they are open and clear them after.
class OnScreen extends ChangeNotifier {
  String? _storeId;
  String? _orderId;

  /// The store whose orders board is open, if any.
  String? get storeId => _storeId;
  set storeId(String? value) {
    if (value == _storeId) return;
    _storeId = value;
    notifyListeners();
  }

  /// The order whose screen is open, if any.
  String? get orderId => _orderId;
  set orderId(String? value) {
    if (value == _orderId) return;
    _orderId = value;
    notifyListeners();
  }
}

/// Whether a notification that arrived while the app is open should still be
/// shown: not when it is about the screen already in front of the person.
bool showInForeground(Map<String, String> data, OnScreen onScreen) {
  switch (data['side']) {
    case 'store':
      final storeId = data['storeId'];
      return storeId == null || storeId != onScreen.storeId;
    case 'customer':
      final orderId = data['orderId'];
      return orderId == null || orderId != onScreen.orderId;
    default:
      return true;
  }
}

/// Order notifications on this device: registering it with the server,
/// asking permission, showing messages that arrive while the app is open.
abstract interface class PushService {
  /// Whether notifications can work here at all. False without Firebase, so
  /// a "denied" answer there isn't shown to the person as "switched off".
  bool get available;

  /// Creates the channels, then keeps this device registered for whoever is
  /// signed in in [accounts] (when permission is granted), including after
  /// the token changes. Calls [onTap] when a notification is tapped, once
  /// for the one that launched the app and for each later one.
  Future<void> start({
    required AccountRepository accounts,
    required void Function(PushTap tap) onTap,
  });

  /// The current permission, without asking.
  Future<PushPermission> permission();

  /// Asks for permission, once. After a "no" it only returns the current
  /// state, without a prompt.
  Future<PushPermission> ask();

  /// Opens the phone's notification settings for QuickServe.
  Future<void> openSettings();

  /// Stops this device being notified for the signed-in account. Never
  /// throws.
  Future<void> unregister();

  /// Registers this device again for the signed-in account after an
  /// [unregister] the person then didn't go through with (a delete that the
  /// password refused). Never throws.
  Future<void> resume();

  /// What the person is looking at.
  OnScreen get onScreen;
}

/// Used where notifications can't work (no Firebase, tests without a fake).
class NoPushService implements PushService {
  const NoPushService();

  static final _onScreen = OnScreen();

  @override
  bool get available => false;

  @override
  Future<void> start({
    required AccountRepository accounts,
    required void Function(PushTap tap) onTap,
  }) async {}

  @override
  Future<PushPermission> permission() async => PushPermission.denied;

  @override
  Future<PushPermission> ask() async => PushPermission.denied;

  @override
  Future<void> openSettings() async {}

  @override
  Future<void> unregister() async {}

  @override
  Future<void> resume() async {}

  @override
  OnScreen get onScreen => _onScreen;
}

/// Hands the [PushService] down the tree. Without one above,
/// [PushScope.of] gives [NoPushService].
class PushScope extends InheritedWidget {
  const PushScope({super.key, required this.push, required super.child});

  final PushService push;

  static PushService of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PushScope>()?.push ??
      const NoPushService();

  @override
  bool updateShouldNotify(PushScope oldWidget) => push != oldWidget.push;
}
