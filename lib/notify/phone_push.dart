import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../account/account.dart';
import 'push_service.dart';
import 'server.dart';

/// Shared preferences key: set once the permission prompt has been shown.
const pushAskedKey = 'push-asked';

/// The channel for the store's "new order" and payment messages: the chime.
const storeOrdersChannel = 'store_orders';

/// The channel for everything a customer is told about their order.
const orderUpdatesChannel = 'order_updates';

/// The small white mark shown in the status bar (an Android drawable).
const notificationIcon = 'ic_stat_quickserve';

/// Tells the notification server which phone to notify, and which not to.
/// Never throws; a failure is only logged.
class DeviceRegistrar {
  DeviceRegistrar(this.idToken, {http.Client? client})
    : _client = client ?? http.Client();

  /// The signed-in user's Firebase ID token; null when nobody is signed in.
  final Future<String?> Function() idToken;

  final http.Client _client;

  Uri get _url => Uri.parse('$notifyServerUrl/api/devices');

  /// True when the server took [token] for the signed-in user.
  Future<bool> register(String token) async {
    return _send(
      'register',
      (headers) => _client.post(
        _url,
        headers: headers,
        body: jsonEncode({'token': token, 'platform': 'android'}),
      ),
      const Duration(seconds: 15),
    );
  }

  /// True when the server forgot [token] for the signed-in user.
  Future<bool> unregister(String token) async {
    return _send('unregister', (headers) {
      final request = http.Request('DELETE', _url)
        ..headers.addAll(headers)
        ..body = jsonEncode({'token': token});
      return _client.send(request).then(http.Response.fromStream);
    }, const Duration(seconds: 8));
  }

  Future<bool> _send(
    String what,
    Future<http.Response> Function(Map<String, String> headers) call,
    Duration timeout,
  ) async {
    if (notifyServerUrl.isEmpty) return false;
    try {
      final id = await idToken();
      if (id == null || id.isEmpty) return false;
      final response = await call({
        'Authorization': 'Bearer $id',
        'Content-Type': 'application/json',
      }).timeout(timeout);
      if (response.statusCode >= 200 && response.statusCode < 300) return true;
      debugPrint('Device $what refused: ${response.statusCode}');
    } on Object catch (e) {
      debugPrint('Device $what failed: $e');
    }
    return false;
  }
}

/// Order notifications on an Android phone: Firebase Cloud Messaging brings
/// them in (the system shows them itself while the app is closed) and
/// `flutter_local_notifications` shows the ones that arrive while it is open.
///
/// Every plugin call is wrapped, so a phone without Google Play services, or
/// a plugin failure, leaves the app working without notifications.
class PhonePushService implements PushService {
  PhonePushService({DeviceRegistrar? registrar})
    : _registrar =
          registrar ??
          DeviceRegistrar(
            () async => FirebaseAuth.instance.currentUser?.getIdToken(),
          );

  final DeviceRegistrar _registrar;
  final _local = FlutterLocalNotificationsPlugin();

  @override
  final OnScreen onScreen = OnScreen();

  AccountRepository? _accounts;
  void Function(PushTap tap)? _onTap;
  var _started = false;

  /// `uid|token` of the last registration the server accepted, so the same
  /// pair isn't sent twice.
  String? _registered;

  /// The token registered last, for [unregister].
  String? _lastToken;

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  // ignore: deprecated_member_use
  Future<String?> _token() => _messaging.getToken();

  @override
  Future<void> start({
    required AccountRepository accounts,
    required void Function(PushTap tap) onTap,
  }) async {
    if (_started) return;
    _started = true;
    _accounts = accounts;
    _onTap = onTap;

    await _guard('set up notifications', _setUpLocal);
    await _guard('listen for messages', () async {
      FirebaseMessaging.onMessage.listen(_onForegroundMessage);
      FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => _deliver(PushTap.fromData(message.data)),
      );
      // The token API is marked deprecated in favour of installation IDs, but
      // those are opt-in and the server sends to registration tokens.
      // ignore: deprecated_member_use
      _messaging.onTokenRefresh.listen(
        (token) => unawaited(_register(token: token)),
        onError: (Object e) => debugPrint('Token refresh failed: $e'),
      );
    });
    await _guard('read the launching message', () async {
      final initial = await _messaging.getInitialMessage();
      if (initial != null) _deliver(PushTap.fromData(initial.data));
    });
    await _guard('read the launching notification', () async {
      final launch = await _local.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        _deliverPayload(launch!.notificationResponse?.payload);
      }
    });
    await _guard('watch the signed-in user', () async {
      accounts.watchUser().listen((user) {
        if (user != null) unawaited(_register());
      }, onError: (Object e) => debugPrint('Account state unavailable: $e'));
      if (accounts.currentUser != null) unawaited(_register());
    });
  }

  Future<void> _setUpLocal() async {
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(notificationIcon),
      ),
      onDidReceiveNotificationResponse: (response) =>
          _deliverPayload(response.payload),
    );
    final android = _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        storeOrdersChannel,
        'New orders',
        description: 'A customer places, pays for or cancels an order.',
        importance: Importance.high,
        sound: RawResourceAndroidNotificationSound('new_order'),
        enableVibration: true,
      ),
    );
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        orderUpdatesChannel,
        'Order updates',
        description: 'Your payment is confirmed or your order is ready.',
        importance: Importance.high,
        enableVibration: true,
      ),
    );
  }

  void _deliver(PushTap? tap) {
    if (tap != null) _onTap?.call(tap);
  }

  void _deliverPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      final data = jsonDecode(payload);
      if (data is Map<String, dynamic>) _deliver(PushTap.fromData(data));
    } on Object catch (e) {
      debugPrint('Notification payload unreadable: $e');
    }
  }

  Future<void> _onForegroundMessage(RemoteMessage message) async {
    await _guard('show a notification', () async {
      final data = {
        for (final entry in message.data.entries) entry.key: '${entry.value}',
      };
      if (!showInForeground(data, onScreen)) return;
      final notification = message.notification;
      final title = notification?.title;
      final body = notification?.body;
      if (title == null && body == null) return;
      final isStore = data['side'] == 'store';
      final channel = isStore ? storeOrdersChannel : orderUpdatesChannel;
      final orderId = data['orderId'];
      final side = data['side'];
      await _local.show(
        // With the same tag, id 0 replaces the system's own copy too.
        id: 0,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channel,
            isStore ? 'New orders' : 'Order updates',
            importance: Importance.high,
            priority: Priority.high,
            icon: notificationIcon,
            sound: isStore
                ? const RawResourceAndroidNotificationSound('new_order')
                : null,
            tag: orderId != null && side != null ? '$orderId-$side' : null,
          ),
        ),
        payload: jsonEncode(data),
      );
    });
  }

  /// Registers this phone for the signed-in user when permission is granted.
  /// [token] is a fresh one from a refresh; otherwise the current one.
  Future<void> _register({String? token}) async {
    await _guard('register this phone', () async {
      final user = _accounts?.currentUser;
      if (user == null) return;
      if (await permission() != PushPermission.granted) return;
      final current = token ?? await _token();
      if (current == null || current.isEmpty) return;
      final key = '${user.uid}|$current';
      if (key == _registered) return;
      if (await _registrar.register(current)) {
        _registered = key;
        _lastToken = current;
      }
    });
  }

  @override
  Future<PushPermission> permission() async {
    try {
      final settings = await _messaging.getNotificationSettings();
      switch (settings.authorizationStatus) {
        case AuthorizationStatus.authorized:
        case AuthorizationStatus.provisional:
          return PushPermission.granted;
        case AuthorizationStatus.denied:
        case AuthorizationStatus.deniedPermanently:
        case AuthorizationStatus.notDetermined:
          final prefs = await SharedPreferences.getInstance();
          return (prefs.getBool(pushAskedKey) ?? false)
              ? PushPermission.denied
              : PushPermission.notAsked;
      }
    } on Object catch (e) {
      debugPrint('Notification permission unknown: $e');
      return PushPermission.denied;
    }
  }

  @override
  Future<PushPermission> ask() async {
    try {
      final now = await permission();
      if (now != PushPermission.notAsked) return now;
      // Remember the asking first: an answer of "no" must never ask again.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(pushAskedKey, true);
      await _messaging.requestPermission();
      final after = await permission();
      if (after == PushPermission.granted) unawaited(_register());
      return after;
    } on Object catch (e) {
      debugPrint('Notification permission not asked: $e');
      return PushPermission.denied;
    }
  }

  @override
  Future<void> openSettings() => _guard('open notification settings', () async {
    final android = _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.openAppNotificationSettings();
  });

  @override
  Future<void> unregister() async {
    await _guard('unregister this phone', () async {
      final token = _lastToken ?? await _token();
      _registered = null;
      _lastToken = null;
      if (token != null && token.isNotEmpty) {
        await _registrar.unregister(token);
      }
    });
  }

  /// Runs [action]; whatever it throws is logged, never passed on.
  Future<void> _guard(String what, Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      debugPrint('Could not $what: $e');
    }
  }
}
