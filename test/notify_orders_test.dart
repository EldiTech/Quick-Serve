import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quickserve/device/device_services.dart';
import 'package:quickserve/notify/notifier.dart';
import 'package:quickserve/notify/notifying_orders.dart';
import 'package:quickserve/order/chat_message.dart';
import 'package:quickserve/order/order_record.dart';
import 'package:quickserve/order/order_repository.dart';

import 'support/fake_notifier.dart';
import 'support/fake_orders.dart';

const testServer = 'https://notify.test';

Map<String, dynamic> _order() => {
  'uid': 'u1',
  'storeId': 's1',
  'storeName': 'Kape',
  'customer': {'name': 'Ana', 'phone': '0917'},
  'items': <Object?>[],
  'total': 100,
  'status': 'sent',
  'payment': {'state': 'due'},
};

void main() {
  late FakeOrderRepository inner;
  late FakeNotifier notifier;
  late NotifyingOrderRepository orders;

  setUp(() {
    inner = FakeOrderRepository();
    notifier = FakeNotifier();
    orders = NotifyingOrderRepository(inner, notifier);
  });

  test('place that creates the order tells the server', () async {
    expect(await orders.place('o1', _order()), isNull);
    expect(notifier.calls, ['o1']);
    expect(inner.placed.containsKey('o1'), isTrue);
  });

  test('a retried place that finds an earlier send tells the server too', () async {
    // The earlier try may have got through without the server being told;
    // the server's once-only claim stops a second message.
    inner.put('o1', _order());
    expect(await orders.place('o1', _order()), isNotNull);
    expect(notifier.calls, ['o1']);
  });

  test('place that fails does not, and rethrows', () async {
    inner.failNext = 1;
    await expectLater(
      orders.place('o1', _order()),
      throwsA(isA<OrderException>()),
    );
    expect(notifier.calls, isEmpty);
  });

  test('change that saves tells the server', () async {
    inner.put('o1', _order());
    final seen = OrderRecord.fromMap('o1', inner.placed['o1']!);
    await orders.change(seen, {'status': 'confirmed'});
    expect(notifier.calls, ['o1']);
    expect(inner.placed['o1']!['status'], 'confirmed');
  });

  test('change that was not saved (timeout) still tells the server, and '
      'rethrows', () async {
    // A write that timed out may still land; the notifier's delayed retry
    // gives it time, and the server refuses if nothing changed.
    inner.put('o1', _order());
    final seen = OrderRecord.fromMap('o1', inner.placed['o1']!);
    inner.failChanges = 1;
    await expectLater(
      orders.change(seen, {'status': 'confirmed'}),
      throwsA(
        isA<OrderException>().having((e) => e.message, 'message', notSavedMessage),
      ),
    );
    expect(notifier.calls, ['o1']);
  });

  test('change that lost to someone else does not, and rethrows', () async {
    inner.put('o1', _order());
    final seen = OrderRecord.fromMap('o1', inner.placed['o1']!);
    inner.storeSets('o1', {'status': 'cancelled'}); // moved first
    await expectLater(
      orders.change(seen, {'status': 'confirmed'}),
      throwsA(
        isA<OrderException>().having(
          (e) => e.message,
          'message',
          orderChangedMessage,
        ),
      ),
    );
    expect(notifier.calls, isEmpty);
  });

  test('chat and receipts do not', () async {
    inner.put('o1', {..._order(), 'status': 'confirmed'});
    await orders.uploadReceipt(
      'o1',
      PickedImage(Uint8List.fromList([1, 2]), 1, 1),
    );
    await orders.sendMessage(
      'o1',
      from: ChatSide.customer,
      uid: 'u1',
      id: 'm1',
      text: 'hi',
    );
    await orders.markChatRead('o1', ChatSide.customer, 0);
    expect(notifier.calls, isEmpty);
    expect(inner.uploadCalls, 1);
    expect(inner.sentIds, ['m1']);
    expect(inner.markReadCalls, 1);
  });

  test('everything else is passed through', () async {
    inner.put('o1', _order());
    expect(orders.newOrderId(), 'order1');
    expect(orders.newMessageId('o1'), 'm1');
    expect((await orders.watchOrder('o1').first)?.id, 'o1');
    expect(await orders.watchMine('u1').first, hasLength(1));
    expect(
      await orders.watchStoreOrders('s1', DateTime.utc(2026)).first,
      hasLength(1),
    );
    expect(await orders.watchMessages('o1').first, isEmpty);
    expect(await orders.receipt('o1'), isNull);
  });

  group('HttpNotifier', () {
    test('sends the bearer token and the order id', () async {
      final requests = <http.Request>[];
      final notifier = HttpNotifier(
        () async => 'tok',
        client: MockClient((r) async {
          requests.add(r);
          return http.Response('{"sent":1}', 200);
        }),
        retryAfter: Duration.zero,
        serverUrl: testServer,
      );
      notifier.orderChanged('o1');
      await notifier.lastSend;
      expect(requests, hasLength(1));
      expect(requests.single.method, 'POST');
      expect(requests.single.url.toString(), '$testServer/api/notify');
      expect(requests.single.headers['Authorization'], 'Bearer tok');
      expect(requests.single.headers['Content-Type'], contains('json'));
      expect(jsonDecode(requests.single.body), {'orderId': 'o1'});
    });

    test('retries once then gives up quietly', () async {
      var count = 0;
      final notifier = HttpNotifier(
        () async => 'tok',
        client: MockClient((r) async {
          count++;
          return http.Response('boom', 500);
        }),
        retryAfter: Duration.zero,
        serverUrl: testServer,
      );
      notifier.orderChanged('o1');
      await notifier.lastSend;
      expect(count, 2);
    });

    test('retries once after a thrown error, then gives up', () async {
      var count = 0;
      final notifier = HttpNotifier(
        () async => 'tok',
        client: MockClient((r) async {
          count++;
          throw http.ClientException('offline');
        }),
        retryAfter: Duration.zero,
        serverUrl: testServer,
      );
      notifier.orderChanged('o1');
      await notifier.lastSend;
      expect(count, 2);
    });

    test('a retry that gets through stops there', () async {
      var count = 0;
      final notifier = HttpNotifier(
        () async => 'tok',
        client: MockClient((r) async {
          count++;
          return http.Response('', count == 1 ? 503 : 200);
        }),
        retryAfter: Duration.zero,
        serverUrl: testServer,
      );
      notifier.orderChanged('o1');
      await notifier.lastSend;
      expect(count, 2);
    });

    test('does not retry a 4xx', () async {
      var count = 0;
      final notifier = HttpNotifier(
        () async => 'tok',
        client: MockClient((r) async {
          count++;
          return http.Response('no', 403);
        }),
        retryAfter: Duration.zero,
        serverUrl: testServer,
      );
      notifier.orderChanged('o1');
      await notifier.lastSend;
      expect(count, 1);
    });

    test('does nothing without a token', () async {
      var count = 0;
      final notifier = HttpNotifier(
        () async => null,
        client: MockClient((r) async {
          count++;
          return http.Response('', 200);
        }),
        retryAfter: Duration.zero,
        serverUrl: testServer,
      );
      notifier.orderChanged('o1');
      await notifier.lastSend;
      expect(count, 0);
    });

    test('a token that cannot be fetched does not throw', () async {
      var count = 0;
      final notifier = HttpNotifier(
        () async => throw StateError('no auth'),
        client: MockClient((r) async {
          count++;
          return http.Response('', 200);
        }),
        retryAfter: Duration.zero,
        serverUrl: testServer,
      );
      notifier.orderChanged('o1');
      await notifier.lastSend;
      expect(count, 0);
    });
  });

  group('without a server address', () {
    test('HttpNotifier makes no request', () async {
      var count = 0;
      final notifier = HttpNotifier(
        () async => 'tok',
        client: MockClient((r) async {
          count++;
          return http.Response('', 200);
        }),
        retryAfter: Duration.zero,
        serverUrl: '',
      );
      notifier.orderChanged('o1');
      await notifier.lastSend;
      expect(count, 0);
    });
  });

  test('NoNotifier does nothing', () {
    const NoNotifier().orderChanged('o1');
  });
}
