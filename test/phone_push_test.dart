import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quickserve/notify/phone_push.dart';
import 'package:quickserve/notify/push_platform.dart';
import 'package:quickserve/notify/push_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_accounts.dart';

/// A [PushPlatform] that records what it is asked.
class FakePlatform implements PushPlatform {
  bool isAllowed = true;
  bool grantOnRequest = true;
  var requests = 0;
  var settingsOpened = 0;
  String? currentToken = 'tok-1';
  String? launch;
  PushMessage? initial;
  bool setUpFails = false;
  bool tokenFails = false;
  bool deleteFails = false;
  var deletes = 0;
  void Function(String? payload)? tapLocal;

  final shown =
      <({String channel, String? title, String? tag, String payload})>[];
  final messages = StreamController<PushMessage>.broadcast();
  final opened = StreamController<PushMessage>.broadcast();
  final refreshes = StreamController<String>.broadcast();

  @override
  Future<void> setUpLocal({
    required void Function(String? payload) onTap,
  }) async {
    if (setUpFails) throw StateError('no plugin');
    tapLocal = onTap;
  }

  @override
  Future<String?> launchPayload() async => launch;

  @override
  Stream<PushMessage> get onMessage => messages.stream;

  @override
  Stream<PushMessage> get onMessageOpenedApp => opened.stream;

  @override
  Future<PushMessage?> initialMessage() async => initial;

  @override
  Future<String?> token() async {
    if (tokenFails) throw StateError('no play services');
    return currentToken;
  }

  @override
  Stream<String> get onTokenRefresh => refreshes.stream;

  @override
  Future<void> deleteToken() async {
    deletes++;
    if (deleteFails) throw StateError('no play services');
  }

  @override
  Future<bool> allowed() async => isAllowed;

  @override
  Future<void> requestPermission() async {
    requests++;
    isAllowed = grantOnRequest;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<void> showLocal({
    required String channelId,
    required String? title,
    required String? body,
    required String? tag,
    required String payload,
  }) async {
    shown.add((channel: channelId, title: title, tag: tag, payload: payload));
  }
}

/// A server that records every call as `METHOD token bearer`.
class FakeServer {
  final calls = <String>[];
  var status = 204;

  /// Every call fails as if the server were unreachable.
  var unreachable = false;

  http.Client get client => MockClient((request) async {
    final token = (jsonDecode(request.body) as Map)['token'];
    calls.add('${request.method} $token ${request.headers['Authorization']}');
    if (unreachable) throw http.ClientException('offline');
    return http.Response('', status);
  });
}

const storeData = {
  'orderId': 'o1',
  'storeId': 's1',
  'side': 'store',
  'event': 'new',
};
const customerData = {
  'orderId': 'o1',
  'storeId': 's1',
  'side': 'customer',
  'event': 'ready',
};

void main() {
  late FakePlatform platform;
  late FakeServer server;
  late FakeAccountRepository accounts;
  late PhonePushService push;
  late List<PushTap> taps;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    platform = FakePlatform();
    server = FakeServer();
    accounts = FakeAccountRepository.signedIn();
    taps = [];
    push = PhonePushService(
      platform: platform,
      registrar: DeviceRegistrar(
        // The bearer says which account it was sent for.
        () async => 'id-${accounts.currentUser?.uid}',
        client: server.client,
        serverUrl: 'https://notify.test',
      ),
    );
  });

  Future<void> start() async {
    await push.start(accounts: accounts, onTap: taps.add);
    await pumpEventQueue();
    await push.idle;
  }

  String uid() => accounts.currentUser!.uid;

  group('permission and asking', () {
    test('granted when the phone allows it', () async {
      expect(await push.permission(), PushPermission.granted);
    });

    test('notAsked before the prompt, denied after a no', () async {
      platform.isAllowed = false;
      expect(await push.permission(), PushPermission.notAsked);
      SharedPreferences.setMockInitialValues({pushAskedKey: true});
      expect(await push.permission(), PushPermission.denied);
    });

    test('ask() prompts once; a later ask() only reports', () async {
      platform
        ..isAllowed = false
        ..grantOnRequest = false;
      expect(await push.ask(), PushPermission.denied);
      expect(platform.requests, 1);
      expect(await push.ask(), PushPermission.denied);
      expect(platform.requests, 1);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(pushAskedKey), isTrue);
    });

    test('ask() when already granted does not prompt', () async {
      expect(await push.ask(), PushPermission.granted);
      expect(platform.requests, 0);
    });

    test('a yes registers the phone', () async {
      platform
        ..isAllowed = false
        ..grantOnRequest = true;
      await start();
      expect(server.calls, isEmpty);
      expect(await push.ask(), PushPermission.granted);
      await pumpEventQueue();
      await push.idle;
      expect(server.calls, ['POST tok-1 Bearer id-${uid()}']);
    });

    test('turning notifications on in Settings registers the phone, once',
        () async {
      platform.isAllowed = false;
      await start();
      expect(await push.permission(), PushPermission.notAsked);
      await push.idle;
      expect(server.calls, isEmpty);

      platform.isAllowed = true; // switched on in the phone's Settings
      expect(await push.permission(), PushPermission.granted);
      await pumpEventQueue();
      await push.idle;
      expect(server.calls, ['POST tok-1 Bearer id-${uid()}']);

      expect(await push.permission(), PushPermission.granted);
      await pumpEventQueue();
      await push.idle;
      expect(server.calls, hasLength(1)); // same user and token: free
    });

    test('a plugin failure reads as denied and never throws', () async {
      final broken = PhonePushService(platform: _Broken());
      expect(await broken.permission(), PushPermission.denied);
      expect(await broken.ask(), PushPermission.denied);
      await broken.openSettings();
    });

    test('openSettings goes to the platform', () async {
      await push.openSettings();
      expect(platform.settingsOpened, 1);
    });
  });

  group('registering', () {
    test(
      'signing in registers once; the same user and token not again',
      () async {
        await start();
        expect(server.calls, ['POST tok-1 Bearer id-${uid()}']);
        await accounts.updateDetails(name: 'Ana B'); // the stream emits again
        await pumpEventQueue();
        await push.idle;
        expect(server.calls, hasLength(1));
      },
    );

    test('nobody signed in: nothing is sent until someone is', () async {
      await accounts.logOut();
      await start();
      expect(server.calls, isEmpty);
      accounts.addAccount(
        name: 'Ben',
        email: 'ben@example.com',
        password: 'pw-pw-pw',
      );
      await accounts.logIn(email: 'ben@example.com', password: 'pw-pw-pw');
      await pumpEventQueue();
      await push.idle;
      expect(server.calls, ['POST tok-1 Bearer id-${uid()}']);
    });

    test('permission not granted: nothing is sent', () async {
      platform.isAllowed = false;
      await start();
      expect(server.calls, isEmpty);
    });

    test(
      'a different user on the same phone registers under the new uid',
      () async {
        await start();
        final first = uid();
        await push.unregister();
        await accounts.logOut();
        accounts.addAccount(
          name: 'Ben',
          email: 'ben@example.com',
          password: 'pw-pw-pw',
        );
        await accounts.logIn(email: 'ben@example.com', password: 'pw-pw-pw');
        await pumpEventQueue();
        await push.idle;
        expect(server.calls, [
          'POST tok-1 Bearer id-$first',
          'DELETE tok-1 Bearer id-$first',
          'POST tok-1 Bearer id-${uid()}',
        ]);
        expect(uid(), isNot(first));
      },
    );

    test('a refreshed token registers again', () async {
      await start();
      platform.refreshes.add('tok-2');
      await pumpEventQueue();
      await push.idle;
      expect(server.calls, [
        'POST tok-1 Bearer id-${uid()}',
        'POST tok-2 Bearer id-${uid()}',
      ]);
    });

    test(
      'a refused registration is tried again on the next sign-in event',
      () async {
        server.status = 500;
        await start();
        final tried = server.calls.length;
        expect(tried, greaterThan(0));
        server.status = 204;
        await accounts.updateDetails(name: 'Ana B');
        await pumpEventQueue();
        await push.idle;
        expect(server.calls, hasLength(tried + 1));
        await accounts.updateDetails(name: 'Ana C');
        await pumpEventQueue();
        await push.idle;
        expect(server.calls, hasLength(tried + 1)); // accepted: not again
      },
    );

    test('Play services failing leaves the app working', () async {
      platform.tokenFails = true;
      await start();
      expect(server.calls, isEmpty);
      platform.setUpFails = true;
      final other = PhonePushService(platform: platform);
      await other.start(accounts: accounts, onTap: taps.add);
    });
  });

  group('unregistering', () {
    test('sends DELETE with the registered token', () async {
      await start();
      platform.currentToken = 'tok-9'; // rotated without a refresh event
      await push.unregister();
      expect(server.calls.last, 'DELETE tok-1 Bearer id-${uid()}');
    });

    test(
      'with no registration it still sends DELETE with the current token',
      () async {
        server.status = 500;
        await start();
        server.calls.clear();
        server.status = 204;
        await push.unregister();
        expect(server.calls, ['DELETE tok-1 Bearer id-${uid()}']);
      },
    );

    test('a registration in flight can not land after the DELETE', () async {
      final gate = Completer<void>();
      final slow = PhonePushService(
        platform: platform,
        registrar: DeviceRegistrar(() async {
          await gate.future;
          return 'id-${accounts.currentUser?.uid}';
        }, client: server.client, serverUrl: 'https://notify.test'),
      );
      await slow.start(accounts: accounts, onTap: taps.add);
      await pumpEventQueue(); // the POST is now waiting on the gate
      final done = slow.unregister();
      await pumpEventQueue();
      expect(server.calls, isEmpty);
      gate.complete();
      await done;
      await slow.idle;
      expect(server.calls.map((c) => c.split(' ').first), ['POST', 'DELETE']);
    });

    test('the phone token is dropped even when the server is unreachable',
        () async {
      await start();
      server.unreachable = true;
      await push.unregister();
      expect(server.calls.last, startsWith('DELETE tok-1'));
      expect(platform.deletes, 1);
    });

    test('a token that can not be dropped does not throw', () async {
      await start();
      platform.deleteFails = true;
      await push.unregister();
      expect(platform.deletes, 1);
    });

    test('after sign-out the next sign-in registers the fresh token',
        () async {
      await start();
      await push.unregister();
      await accounts.logOut();
      platform.currentToken = 'tok-fresh'; // what Firebase issues afterwards
      accounts.addAccount(
        name: 'Ben',
        email: 'ben@example.com',
        password: 'pw-pw-pw',
      );
      await accounts.logIn(email: 'ben@example.com', password: 'pw-pw-pw');
      await pumpEventQueue();
      await push.idle;
      expect(server.calls.last, 'POST tok-fresh Bearer id-${uid()}');
    });

    test('a token refreshed by the drop does not re-register the account '
        'being signed out', () async {
      await start();
      await push.unregister();
      platform.refreshes.add('tok-fresh'); // still signed in for a moment
      await pumpEventQueue();
      await push.idle;
      expect(server.calls.map((c) => c.split(' ').first), ['POST', 'DELETE']);
    });

    test('resume registers again after an unregister that was not followed '
        'by a log out', () async {
      await start();
      await push.unregister();
      platform.currentToken = 'tok-fresh';
      await push.resume();
      expect(server.calls.last, 'POST tok-fresh Bearer id-${uid()}');
    });

    test('never throws, even if the token can not be read', () async {
      platform.tokenFails = true;
      await push.unregister();
      expect(server.calls, isEmpty);
    });
  });

  group('messages while the app is open', () {
    PushMessage message(Map<String, dynamic> data) =>
        PushMessage(data: data, title: 'New order', body: 'Ana');

    test(
      'a store message is shown on the chime channel with its tag',
      () async {
        await start();
        platform.messages.add(message(storeData));
        await pumpEventQueue();
        expect(platform.shown, hasLength(1));
        expect(platform.shown.single.channel, 'store_orders');
        expect(platform.shown.single.tag, 'o1-store');
        expect(jsonDecode(platform.shown.single.payload), storeData);
      },
    );

    test('a customer message goes on the updates channel', () async {
      await start();
      platform.messages.add(message(customerData));
      await pumpEventQueue();
      expect(platform.shown.single.channel, 'order_updates');
      expect(platform.shown.single.tag, 'o1-customer');
    });

    test('hidden while that store screen is open, shown for another', () async {
      await start();
      push.onScreen.storeId = 's1';
      platform.messages.add(message(storeData));
      await pumpEventQueue();
      expect(platform.shown, isEmpty);
      push.onScreen.storeId = 's2';
      platform.messages.add(message(storeData));
      await pumpEventQueue();
      expect(platform.shown, hasLength(1));
    });

    test("a customer message is hidden only on that order's screen", () async {
      await start();
      push.onScreen.orderId = 'o1';
      platform.messages.add(message(customerData));
      await pumpEventQueue();
      expect(platform.shown, isEmpty);
      push.onScreen.orderId = 'o2';
      platform.messages.add(message(customerData));
      await pumpEventQueue();
      expect(platform.shown, hasLength(1));
    });

    test('a message with no words is not shown', () async {
      await start();
      platform.messages.add(const PushMessage(data: storeData));
      await pumpEventQueue();
      expect(platform.shown, isEmpty);
    });
  });

  group('taps', () {
    test(
      'a tap in the background, the launching message and a local tap',
      () async {
        platform.initial = const PushMessage(data: customerData);
        await start();
        expect(
          taps.single,
          const PushTap(orderId: 'o1', storeId: 's1', side: 'customer'),
        );

        platform.opened.add(const PushMessage(data: storeData));
        await pumpEventQueue();
        expect(taps.last.side, 'store');

        platform.tapLocal!(jsonEncode(storeData));
        platform.tapLocal!('not json');
        platform.tapLocal!(null);
        platform.opened.add(const PushMessage(data: {'orderId': 'x'}));
        await pumpEventQueue();
        expect(taps, hasLength(3));
      },
    );

    test('the notification that launched the app is delivered', () async {
      platform.launch = jsonEncode(customerData);
      await start();
      expect(taps.single.side, 'customer');
    });

    test('start twice sets up once', () async {
      await start();
      await start();
      expect(server.calls, hasLength(1));
    });
  });
}

/// Every call fails.
class _Broken extends FakePlatform {
  @override
  Future<bool> allowed() async => throw StateError('broken');

  @override
  Future<void> openSettings() async => throw StateError('broken');
}
