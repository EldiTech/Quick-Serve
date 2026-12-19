import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// The channel for the store's "new order" and payment messages: the chime.
const storeOrdersChannel = 'store_orders';

/// The channel for everything a customer is told about their order.
const orderUpdatesChannel = 'order_updates';

/// The small white mark shown in the status bar (an Android drawable).
const notificationIcon = 'ic_stat_quickserve';

/// A push message as the app needs it: its data, and what it says.
@immutable
class PushMessage {
  const PushMessage({this.data = const {}, this.title, this.body});

  final Map<String, dynamic> data;
  final String? title;
  final String? body;
}

/// Everything [PhonePushService] needs from the phone: Firebase Cloud
/// Messaging and the local notifications plugin. A seam so the service's
/// rules can be tested without either.
abstract interface class PushPlatform {
  /// Sets up the local notifications plugin and creates both channels.
  /// [onTap] gets the payload of a tapped local notification.
  Future<void> setUpLocal({required void Function(String? payload) onTap});

  /// The payload of the local notification that launched the app, if one did.
  Future<String?> launchPayload();

  /// Messages that arrive while the app is open.
  Stream<PushMessage> get onMessage;

  /// A notification tapped while the app was in the background.
  Stream<PushMessage> get onMessageOpenedApp;

  /// The notification whose tap launched the app, if any.
  Future<PushMessage?> initialMessage();

  /// This phone's current registration token.
  Future<String?> token();

  /// Drops this phone's token, so the notifications for the account that
  /// just signed out stop here even if the server could not be told. Firebase
  /// issues a new one afterwards.
  Future<void> deleteToken();

  /// New tokens, when Firebase rotates it.
  Stream<String> get onTokenRefresh;

  /// Whether the phone lets the app show notifications right now.
  Future<bool> allowed();

  /// Shows the system permission prompt (Android 13 and newer).
  Future<void> requestPermission();

  /// Opens the phone's notification settings for the app.
  Future<void> openSettings();

  /// Shows a notification now, on [channelId]. With the same [tag] it
  /// replaces the one the system showed for the same message.
  Future<void> showLocal({
    required String channelId,
    required String? title,
    required String? body,
    required String? tag,
    required String payload,
  });
}

/// The real thing: `firebase_messaging` and `flutter_local_notifications`.
class FirebasePushPlatform implements PushPlatform {
  final _local = FlutterLocalNotificationsPlugin();

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  AndroidFlutterLocalNotificationsPlugin? get _android => _local
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> setUpLocal({
    required void Function(String? payload) onTap,
  }) async {
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(notificationIcon),
      ),
      onDidReceiveNotificationResponse: (response) => onTap(response.payload),
    );
    await _android?.createNotificationChannel(
      const AndroidNotificationChannel(
        storeOrdersChannel,
        'New orders',
        description: 'A customer places, pays for or cancels an order.',
        importance: Importance.high,
        sound: RawResourceAndroidNotificationSound('new_order'),
        enableVibration: true,
      ),
    );
    await _android?.createNotificationChannel(
      const AndroidNotificationChannel(
        orderUpdatesChannel,
        'Order updates',
        description: 'Your payment is confirmed or your order is ready.',
        importance: Importance.high,
        enableVibration: true,
      ),
    );
  }

  @override
  Future<String?> launchPayload() async {
    final launch = await _local.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      return launch!.notificationResponse?.payload;
    }
    return null;
  }

  static PushMessage _message(RemoteMessage m) => PushMessage(
    data: m.data,
    title: m.notification?.title,
    body: m.notification?.body,
  );

  @override
  Stream<PushMessage> get onMessage =>
      FirebaseMessaging.onMessage.map(_message);

  @override
  Stream<PushMessage> get onMessageOpenedApp =>
      FirebaseMessaging.onMessageOpenedApp.map(_message);

  @override
  Future<PushMessage?> initialMessage() async {
    final m = await _messaging.getInitialMessage();
    return m == null ? null : _message(m);
  }

  // The token API is marked deprecated in favour of installation IDs, but
  // those are opt-in and the server sends to registration tokens.
  @override
  // ignore: deprecated_member_use
  Future<String?> token() => _messaging.getToken();

  @override
  // ignore: deprecated_member_use
  Future<void> deleteToken() => _messaging.deleteToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> get onTokenRefresh => _messaging.onTokenRefresh;

  @override
  Future<bool> allowed() async {
    final settings = await _messaging.getNotificationSettings();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  @override
  Future<void> requestPermission() async {
    await _messaging.requestPermission();
  }

  @override
  Future<void> openSettings() async {
    await _android?.openAppNotificationSettings();
  }

  @override
  Future<void> showLocal({
    required String channelId,
    required String? title,
    required String? body,
    required String? tag,
    required String payload,
  }) {
    final isStore = channelId == storeOrdersChannel;
    return _local.show(
      // With the same tag, id 0 replaces the system's own copy too.
      id: 0,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          isStore ? 'New orders' : 'Order updates',
          importance: Importance.high,
          priority: Priority.high,
          icon: notificationIcon,
          sound: isStore
              ? const RawResourceAndroidNotificationSound('new_order')
              : null,
          tag: tag,
        ),
      ),
      payload: payload,
    );
  }
}
