import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'server.dart';

/// Tells the notification server that an order was placed or changed, so it
/// can work out who to notify. Fire and forget: never throws, never waits.
abstract interface class Notifier {
  void orderChanged(String orderId);
}

/// Used where there is no server to tell.
class NoNotifier implements Notifier {
  const NoNotifier();

  @override
  void orderChanged(String orderId) {}
}

/// Posts `{"orderId": id}` to `$serverUrl/api/notify` with the signed-in
/// user's Firebase ID token. A failure (thrown, or a 5xx) is tried once more
/// after [retryAfter]; a 4xx is not. Errors are only logged: a notification
/// that doesn't go out must never affect an order.
class HttpNotifier implements Notifier {
  HttpNotifier(
    this.idToken, {
    http.Client? client,
    this.retryAfter = const Duration(seconds: 3),
    this.serverUrl = notifyServerUrl,
  }) : _client = client ?? http.Client();

  /// The signed-in user's ID token; null when nobody is signed in.
  final Future<String?> Function() idToken;

  /// The server's address; nothing is sent while it is empty.
  final String serverUrl;

  /// How long to wait before the one retry.
  final Duration retryAfter;

  /// How long one try may take.
  static const timeout = Duration(seconds: 15);

  final http.Client _client;

  /// The latest send, finished (never failing); for tests to wait on.
  @visibleForTesting
  Future<void>? lastSend;

  @override
  void orderChanged(String orderId) {
    if (serverUrl.isEmpty) return;
    final send = _send(orderId);
    lastSend = send;
    unawaited(send);
  }

  Future<void> _send(String orderId) async {
    try {
      final token = await idToken();
      if (token == null || token.isEmpty) return;
      if (await _post(orderId, token)) return;
      await Future<void>.delayed(retryAfter);
      await _post(orderId, token);
    } on Object catch (e) {
      debugPrint('Notification server not told: $e');
    }
  }

  /// True when there is nothing more to try: it got through, or the server
  /// turned it down for good (a 4xx).
  Future<bool> _post(String orderId, String token) async {
    try {
      final response = await _client
          .post(
            Uri.parse('$serverUrl/api/notify'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'orderId': orderId}),
          )
          .timeout(timeout);
      if (response.statusCode >= 500) {
        debugPrint('Notification server answered ${response.statusCode}');
        return false;
      }
      if (response.statusCode >= 400) {
        debugPrint('Notification server refused: ${response.statusCode}');
      }
      return true;
    } on Object catch (e) {
      debugPrint('Notification server not reached: $e');
      return false;
    }
  }
}
