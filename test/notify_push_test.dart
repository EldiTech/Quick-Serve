import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quickserve/notify/phone_push.dart';
import 'package:quickserve/notify/push_accounts.dart';
import 'package:quickserve/notify/push_service.dart';

import 'support/fake_accounts.dart';
import 'support/fake_push.dart';

void main() {
  group('foreground rule', () {
    const store = {'side': 'store', 'storeId': 's1', 'orderId': 'o1'};
    const customer = {'side': 'customer', 'storeId': 's1', 'orderId': 'o1'};

    test('store message hidden while that store screen is open', () {
      final screen = OnScreen()..storeId = 's1';
      expect(showInForeground(store, screen), isFalse);
    });

    test('store message shown while another store or no store screen', () {
      expect(showInForeground(store, OnScreen()), isTrue);
      expect(showInForeground(store, OnScreen()..storeId = 's2'), isTrue);
      // Being on the order's screen as a customer doesn't hide the store's.
      expect(showInForeground(store, OnScreen()..orderId = 'o1'), isTrue);
    });

    test("customer message hidden only on that order's screen", () {
      expect(showInForeground(customer, OnScreen()..orderId = 'o1'), isFalse);
      expect(showInForeground(customer, OnScreen()..orderId = 'o2'), isTrue);
      expect(showInForeground(customer, OnScreen()), isTrue);
      expect(showInForeground(customer, OnScreen()..storeId = 's1'), isTrue);
    });
  });

  group('PushAwareAccounts', () {
    test(
      'log out unregisters first, and still logs out when it fails',
      () async {
        final accounts = FakeAccountRepository.signedIn();
        final push = FakePushService()..unregisterFails = true;
        final wrapped = PushAwareAccounts(accounts, push);
        expect(wrapped.currentUser, isNotNull);

        await wrapped.logOut();

        expect(push.unregisters, 1);
        expect(accounts.currentUser, isNull);
      },
    );

    test('log out unregisters while still signed in', () async {
      final accounts = FakeAccountRepository.signedIn();
      final push = FakePushService();
      // Recorded, not expected inside: a failed expect there would be
      // swallowed like any unregister error.
      bool? signedInAtUnregister;
      push.onUnregister = () =>
          signedInAtUnregister = accounts.currentUser != null;
      await PushAwareAccounts(accounts, push).logOut();
      expect(push.unregisters, 1);
      expect(signedInAtUnregister, isTrue);
      expect(accounts.currentUser, isNull);
    });

    test(
      'delete account unregisters while still signed in, then deletes',
      () async {
        final accounts = FakeAccountRepository.signedIn();
        final push = FakePushService();
        bool? signedInAtUnregister;
        push.onUnregister = () =>
            signedInAtUnregister = accounts.currentUser != null;
        await PushAwareAccounts(
          accounts,
          push,
        ).deleteAccount(password: 'secret-pass');
        expect(push.unregisters, 1);
        expect(signedInAtUnregister, isTrue);
        expect(accounts.currentUser, isNull);
      },
    );

    test('delete account still deletes when unregister fails', () async {
      final accounts = FakeAccountRepository.signedIn();
      final push = FakePushService()..unregisterFails = true;
      await PushAwareAccounts(
        accounts,
        push,
      ).deleteAccount(password: 'secret-pass');
      expect(push.unregisters, 1);
      expect(accounts.currentUser, isNull);
    });

    test('a delete that fails (wrong password) puts the phone back, and '
        'rethrows', () async {
      final accounts = FakeAccountRepository.signedIn();
      final push = FakePushService();
      await expectLater(
        PushAwareAccounts(accounts, push).deleteAccount(password: 'wrong'),
        throwsA(anything),
      );
      expect(push.unregisters, 1);
      expect(push.resumes, 1);
      expect(accounts.currentUser, isNotNull);
    });

    test('a delete that works does not put the phone back', () async {
      final accounts = FakeAccountRepository.signedIn();
      final push = FakePushService();
      await PushAwareAccounts(accounts, push)
          .deleteAccount(password: 'secret-pass');
      expect(push.resumes, 0);
    });

    test('everything else is the inner repository', () async {
      final accounts = FakeAccountRepository.signedIn();
      final wrapped = PushAwareAccounts(accounts, FakePushService());
      await wrapped.updateDetails(name: 'Ana B');
      expect(accounts.currentUser!.name, 'Ana B');
      expect(wrapped.currentUser, accounts.currentUser);
    });
  });

  group('PushTap.fromData', () {
    test('reads orderId, storeId and side; null for anything else', () {
      final tap = PushTap.fromData({
        'orderId': 'o1',
        'storeId': 's1',
        'side': 'store',
        'event': 'new',
      });
      expect(tap, isNotNull);
      expect(tap!.orderId, 'o1');
      expect(tap.storeId, 's1');
      expect(tap.side, 'store');
      expect(
        PushTap.fromData({'orderId': 'o', 'storeId': 's', 'side': 'customer'})!
            .side,
        'customer',
      );

      expect(PushTap.fromData(null), isNull);
      expect(PushTap.fromData(const {}), isNull);
      expect(PushTap.fromData({'orderId': 'o1', 'storeId': 's1'}), isNull);
      expect(
        PushTap.fromData({'orderId': 'o1', 'storeId': 's1', 'side': 'admin'}),
        isNull,
      );
      expect(
        PushTap.fromData({'orderId': '', 'storeId': 's1', 'side': 'store'}),
        isNull,
      );
      expect(
        PushTap.fromData({'orderId': 5, 'storeId': 's1', 'side': 'store'}),
        isNull,
      );
    });
  });

  test('NoPushService does nothing and PushScope falls back to it', () async {
    const none = NoPushService();
    expect(await none.permission(), PushPermission.denied);
    expect(await none.ask(), PushPermission.denied);
    await none.unregister();
    await none.resume();
    await none.openSettings();
    expect(none.onScreen.storeId, isNull);
  });

  testWidgets('PushScope hands down its service, NoPushService without one', (
    tester,
  ) async {
    PushService? inside;
    PushService? outside;
    final fake = FakePushService();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            Builder(
              builder: (context) {
                outside = PushScope.of(context);
                return const SizedBox();
              },
            ),
            PushScope(
              push: fake,
              child: Builder(
                builder: (context) {
                  inside = PushScope.of(context);
                  return const SizedBox();
                },
              ),
            ),
          ],
        ),
      ),
    );
    expect(inside, same(fake));
    expect(outside, isA<NoPushService>());
  });

  group('DeviceRegistrar', () {
    test('without a server address it makes no request at all', () async {
      final registrar = DeviceRegistrar(
        () async => fail('no ID token should be fetched'),
        client: MockClient((request) async => fail('no call expected')),
        serverUrl: '',
      );
      expect(await registrar.register('tok'), isFalse);
      expect(await registrar.unregister('tok'), isFalse);
    });

    test('an unregister that hangs gives up after its bound, ID token '
        'included', () async {
      final registrar = DeviceRegistrar(
        () => Completer<String?>().future, // never answers
        client: MockClient((request) async => fail('no call expected')),
        serverUrl: 'https://notify.test',
        unregisterTimeout: const Duration(milliseconds: 50),
      );
      expect(await registrar.unregister('tok'), isFalse);
      expect(DeviceRegistrar.defaultUnregisterTimeout, const Duration(seconds: 5));
    });

    test('registers with the ID token, and unregisters with DELETE', () async {
      final seen = <http.BaseRequest>[];
      final bodies = <String>[];
      final client = MockClient((request) async {
        seen.add(request);
        bodies.add(request.body);
        return http.Response('', 204);
      });
      final registrar = DeviceRegistrar(
        () async => 'id-1',
        client: client,
        serverUrl: 'https://notify.test',
      );

      expect(await registrar.register('tok'), isTrue);
      expect(await registrar.unregister('tok'), isTrue);

      expect(seen.map((r) => r.method), ['POST', 'DELETE']);
      for (final r in seen) {
        expect(r.url.path, '/api/devices');
        expect(r.headers['Authorization'], 'Bearer id-1');
      }
      expect(jsonDecode(bodies[0]), {'token': 'tok', 'platform': 'android'});
      expect(jsonDecode(bodies[1]), {'token': 'tok'});
    });

    test(
      'never throws: nobody signed in, a refusal, a network error',
      () async {
        var calls = 0;
        final failing = DeviceRegistrar(
          () async => 'id',
          serverUrl: 'https://notify.test',
          client: MockClient((request) async {
            calls++;
            if (calls == 1) return http.Response('no', 401);
            throw http.ClientException('offline');
          }),
        );
        expect(await failing.register('t'), isFalse);
        expect(await failing.unregister('t'), isFalse);
        expect(calls, 2);

        final signedOut = DeviceRegistrar(
          () async => null,
          serverUrl: 'https://notify.test',
          client: MockClient((request) async => fail('no call expected')),
        );
        expect(await signedOut.register('t'), isFalse);
        final tokenFails = DeviceRegistrar(
          () async => throw StateError('no token'),
          serverUrl: 'https://notify.test',
          client: MockClient((request) async => fail('no call expected')),
        );
        expect(await tokenFails.unregister('t'), isFalse);
      },
    );
  });
}
