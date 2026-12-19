import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../account/account.dart';
import 'push_platform.dart';
import 'push_service.dart';
import 'server.dart';

/// Shared preferences key: set once the permission prompt has been shown.
const pushAskedKey = 'push-asked';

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
/// them in (the system shows them itself while the app is closed) and the
/// local notifications plugin shows the ones that arrive while it is open.
///
/// Every platform call is wrapped, so a phone without Google Play services,
/// or a plugin failure, leaves the app working without notifications.
class PhonePushService implements PushService {
  PhonePushService({PushPlatform? platform, DeviceRegistrar? registrar})
    : _platform = platform ?? FirebasePushPlatform(),
      _registrar =
          registrar ??
          DeviceRegistrar(
            () async => FirebaseAuth.instance.currentUser?.getIdToken(),
          );

  final PushPlatform _platform;
  final DeviceRegistrar _registrar;

  @override
  bool get available => true;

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

  /// Registering and unregistering run one after the other, so a
  /// registration still in flight when the person logs out can't land after
  /// the unregister.
  Future<void> _queue = Future.value();

  /// Completes when everything asked of the server so far has finished.
  @visibleForTesting
  Future<void> get idle => _queue;

  Future<void> _enqueue(Future<void> Function() job) {
    final next = _queue.then((_) => _guard('talk to the server', job));
    _queue = next;
    return next;
  }

  @override
  Future<void> start({
    required AccountRepository accounts,
    required void Function(PushTap tap) onTap,
  }) async {
    if (_started) return;
    _started = true;
    _accounts = accounts;
    _onTap = onTap;

    await _guard(
      'set up notifications',
      () => _platform.setUpLocal(onTap: _deliverPayload),
    );
    await _guard('listen for messages', () async {
      _platform.onMessage.listen(
        _onForegroundMessage,
        onError: (Object e) => debugPrint('Message failed: $e'),
      );
      _platform.onMessageOpenedApp.listen(
        (message) => _deliver(PushTap.fromData(message.data)),
        onError: (Object e) => debugPrint('Message tap failed: $e'),
      );
      _platform.onTokenRefresh.listen(
        (token) => unawaited(_register(token: token)),
        onError: (Object e) => debugPrint('Token refresh failed: $e'),
      );
    });
    await _guard('read the launching message', () async {
      final initial = await _platform.initialMessage();
      if (initial != null) _deliver(PushTap.fromData(initial.data));
    });
    await _guard('read the launching notification', () async {
      _deliverPayload(await _platform.launchPayload());
    });
    await _guard('watch the signed-in user', () async {
      accounts.watchUser().listen((user) {
        if (user != null) unawaited(_register());
      }, onError: (Object e) => debugPrint('Account state unavailable: $e'));
      if (accounts.currentUser != null) unawaited(_register());
    });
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

  Future<void> _onForegroundMessage(PushMessage message) async {
    await _guard('show a notification', () async {
      final data = {
        for (final entry in message.data.entries) entry.key: '${entry.value}',
      };
      if (!showInForeground(data, onScreen)) return;
      if (message.title == null && message.body == null) return;
      final orderId = data['orderId'];
      final side = data['side'];
      await _platform.showLocal(
        channelId: side == 'store' ? storeOrdersChannel : orderUpdatesChannel,
        title: message.title,
        body: message.body,
        tag: orderId != null && side != null ? '$orderId-$side' : null,
        payload: jsonEncode(data),
      );
    });
  }

  /// Registers this phone for the signed-in user when permission is granted.
  /// [token] is a fresh one from a refresh; otherwise the current one.
  Future<void> _register({String? token}) => _enqueue(() async {
    final user = _accounts?.currentUser;
    if (user == null) return;
    if (await permission() != PushPermission.granted) return;
    final current = token ?? await _platform.token();
    if (current == null || current.isEmpty) return;
    final key = '${user.uid}|$current';
    if (key == _registered) return;
    if (await _registrar.register(current)) {
      _registered = key;
      _lastToken = current;
    }
  });

  @override
  Future<PushPermission> permission() async {
    try {
      if (await _platform.allowed()) return PushPermission.granted;
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getBool(pushAskedKey) ?? false)
          ? PushPermission.denied
          : PushPermission.notAsked;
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
      await _platform.requestPermission();
      final after = await permission();
      if (after == PushPermission.granted) unawaited(_register());
      return after;
    } on Object catch (e) {
      debugPrint('Notification permission not asked: $e');
      return PushPermission.denied;
    }
  }

  @override
  Future<void> openSettings() =>
      _guard('open notification settings', _platform.openSettings);

  @override
  Future<void> unregister() => _enqueue(() async {
    final token = _lastToken ?? await _platform.token();
    _registered = null;
    _lastToken = null;
    if (token != null && token.isNotEmpty) await _registrar.unregister(token);
  });

  /// Runs [action]; whatever it throws is logged, never passed on.
  Future<void> _guard(String what, Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      debugPrint('Could not $what: $e');
    }
  }
}
