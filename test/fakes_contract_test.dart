// The behaviour the screens rely on, pinned on the fakes. The Firestore
// repositories implement the same contract.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickserve/order/chat_message.dart';
import 'package:quickserve/order/order_record.dart';
import 'package:quickserve/order/order_repository.dart';
import 'package:quickserve/order/pickup.dart';
import 'package:quickserve/store_side/owner_repository.dart';
import 'package:quickserve/stores/product_data.dart';

import 'support/fake_orders.dart';
import 'support/fake_owners.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';

void main() {
  testWidgets(".first on every fake's watch finishes inside a widget test", (
    tester,
  ) async {
    // Widget tests run on a fake clock. A watch whose cancel waits on the
    // real event loop would leave .first unfinished there (Order again
    // loads the menu with .first).
    final menus = FakeStoreRepository(
      menus: {
        'drip-and-co': const [
          Product(id: 'latte', name: 'Iced Latte', price: 98),
        ],
      },
    );
    final orders = FakeOrderRepository()..put('o1', sampleOrder());
    final owners = FakeOwnerRepository(
      storesByUid: {
        'u1': ['drip-and-co'],
      },
    );
    List<Product>? menu;
    OrderRecord? order;
    List<String>? mine;
    unawaited(menus.watchMenu('drip-and-co').first.then((m) => menu = m));
    unawaited(orders.watchOrder('o1').first.then((o) => order = o));
    unawaited(owners.watchMyStores('u1').first.then((s) => mine = s));
    await tester.pump();
    expect(menu, hasLength(1));
    expect(order?.id, 'o1');
    expect(mine, ['drip-and-co']);
  });

  test(
    'watchOrder gives the order at once, then again after a change',
    () async {
      final orders = FakeOrderRepository()..put('o1', sampleOrder());
      final seen = <OrderStatus?>[];
      final sub = orders.watchOrder('o1').listen((o) => seen.add(o?.status));
      await pumpEventQueue();
      expect(seen, [OrderStatus.sent]);

      orders.storeSets('o1', {'status': 'cancelled'});
      await pumpEventQueue();
      expect(seen, [OrderStatus.sent, OrderStatus.cancelled]);
      expect(
        (orders.placed['o1']!['updatedAt'] as Timestamp).toDate().toUtc(),
        DateTime.utc(2026, 12, 15, 5, 7),
      );
      await sub.cancel();
    },
  );

  test('watchOrder gives null for an order that does not exist', () async {
    expect(await FakeOrderRepository().watchOrder('nope').first, isNull);
  });

  test(
    'a change from an outdated screen is refused and changes nothing',
    () async {
      final orders = FakeOrderRepository()
        ..put('o1', sampleOrder(payment: {'state': 'checking'}));
      final seen = OrderRecord.fromMap('o1', orders.placed['o1']!);
      // The customer cancels first; this phone hasn't heard yet.
      orders.put('o1', sampleOrder(status: 'cancelled'), notify: false);

      await expectLater(
        orders.change(seen, seen.confirmPaymentChange()),
        throwsA(
          isA<OrderException>().having(
            (e) => e.message,
            'message',
            orderChangedMessage,
          ),
        ),
      );
      expect(orders.placed['o1']!['status'], 'cancelled');
      expect(orders.changeCalls, 1);
    },
  );

  test('a change as seen is applied and stamped', () async {
    final orders = FakeOrderRepository()
      ..put('o1', sampleOrder(payment: {'state': 'checking'}));
    final seen = OrderRecord.fromMap('o1', orders.placed['o1']!);
    await orders.change(seen, seen.confirmPaymentChange());
    final now = OrderRecord.fromMap('o1', orders.placed['o1']!);
    expect(now.status, OrderStatus.confirmed);
    expect(now.payment, PaymentState.received);
    expect(now.updatedAt, DateTime.utc(2026, 12, 15, 5, 7));
  });

  test("watchStoreOrders(since: midnight) keeps yesterday's unfinished "
      "orders and drops yesterday's finished ones", () async {
    final yesterday = DateTime.utc(2026, 12, 14, 3, 0); // Mon 11:00 Manila
    final orders = FakeOrderRepository()
      ..put(
        'old-preparing',
        sampleOrder(status: 'preparing', updatedAt: yesterday),
      )
      ..put('old-done', sampleOrder(status: 'pickedUp', updatedAt: yesterday))
      ..put(
        'today-done',
        sampleOrder(
          status: 'pickedUp',
          updatedAt: DateTime.utc(2026, 12, 15, 1, 0),
        ),
      )
      ..put('elsewhere', sampleOrder(storeId: 'west-side'));
    final midnight = manilaMidnight(DateTime.utc(2026, 12, 15, 2, 0));
    final list = await orders.watchStoreOrders('drip-and-co', midnight).first;
    expect(list.map((o) => o.id).toSet(), {'old-preparing', 'today-done'});
  });

  test('watchMine lists only that customer\'s orders', () async {
    final orders = FakeOrderRepository()
      ..put('mine', sampleOrder())
      ..put('theirs', sampleOrder(uid: 'someone-else'));
    final list = await orders.watchMine('user1abc').first;
    expect(list.map((o) => o.id), ['mine']);
  });

  group('claiming an invite', () {
    FakeOwnerRepository owners() => FakeOwnerRepository(
      invites: {
        'ABCD2345': (
          storeId: 'drip-and-co',
          expiresAt: DateTime.utc(2026, 12, 20),
          usedBy: null,
        ),
      },
    );

    test('works once, and again for the same person', () async {
      final repo = owners();
      final now = DateTime.utc(2026, 12, 15);
      expect(await repo.claim('u1', 'abcd-2345', now: now), 'drip-and-co');
      expect(await repo.watchMyStores('u1').first, ['drip-and-co']);
      expect(await repo.claim('u1', 'ABCD2345', now: now), 'drip-and-co');
    });

    test('is refused once someone else used it', () async {
      final repo = owners();
      final now = DateTime.utc(2026, 12, 15);
      await repo.claim('u1', 'ABCD2345', now: now);
      await expectLater(
        repo.claim('u2', 'ABCD2345', now: now),
        throwsA(
          isA<OwnerException>().having(
            (e) => e.message,
            'message',
            wrongCodeMessage,
          ),
        ),
      );
    });

    test('is refused after it expires', () async {
      await expectLater(
        owners().claim('u1', 'ABCD2345', now: DateTime.utc(2026, 12, 21)),
        throwsA(
          isA<OwnerException>().having(
            (e) => e.message,
            'message',
            expiredCodeMessage,
          ),
        ),
      );
    });

    test('an unknown or malformed code is wrong', () async {
      final now = DateTime.utc(2026, 12, 15);
      for (final code in ['ZZZZ2345', 'nope']) {
        await expectLater(
          owners().claim('u1', code, now: now),
          throwsA(
            isA<OwnerException>().having(
              (e) => e.message,
              'message',
              wrongCodeMessage,
            ),
          ),
        );
      }
    });
  });

  group('chat', () {
    late FakeOrderRepository orders;
    final stamped = DateTime.utc(2026, 12, 15, 3);
    setUp(
      () => orders = FakeOrderRepository()
        ..put(
          'o1',
          sampleOrder(
            status: 'confirmed',
            payment: {'state': 'received'},
            updatedAt: stamped,
          ),
        ),
    );
    OrderRecord o1() => OrderRecord.fromMap('o1', orders.placed['o1']!);
    Matcher failsWith(String message) => throwsA(
      isA<OrderException>().having((e) => e.message, 'message', message),
    );

    test('sending and reading leave updatedAt alone', () async {
      await orders.sendMessage(
        'o1',
        from: ChatSide.customer,
        uid: 'user1abc',
        id: orders.newMessageId('o1'),
        text: 'On my way',
      );
      expect(
        (o1().chatCount, o1().storeUnread, o1().customerUnread),
        (1, 1, 0),
      );
      orders.otherSideSends('o1', ChatSide.store, 'Almost ready');
      await orders.markChatRead('o1', ChatSide.customer, 2);
      expect(
        (o1().chatCount, o1().customerUnread, o1().storeUnread),
        (2, 0, 1),
      );
      expect(o1().updatedAt, stamped);
      expect(
        [for (final m in await orders.watchMessages('o1').first) m.text],
        ['On my way', 'Almost ready'],
      );
    });

    test(
      'a read mark that saw fewer messages than there are changes nothing',
      () async {
        orders.otherSideSends('o1', ChatSide.store, 'Almost ready');
        orders.otherSideSends('o1', ChatSide.store, 'One item is sold out');
        await orders.markChatRead('o1', ChatSide.customer, 1);
        expect((o1().chatCount, o1().customerUnread), (2, 2));
        await orders.markChatRead('o1', ChatSide.customer, 2);
        expect((o1().chatCount, o1().customerUnread), (2, 0));
      },
    );

    test('a message names itself as the order\'s last', () async {
      final id = orders.newMessageId('o1');
      await orders.sendMessage(
        'o1',
        from: ChatSide.customer,
        uid: 'user1abc',
        id: id,
        text: 'On my way',
      );
      expect((orders.placed['o1']!['chat'] as Map)['last'], id);
    });

    test('a retry of a saved message writes nothing', () async {
      orders.sendCommitThenFail = 1;
      await expectLater(
        orders.sendMessage(
          'o1',
          from: ChatSide.customer,
          uid: 'u',
          id: 'm1',
          text: 'Hi',
        ),
        failsWith(chatNotSentMessage),
      );
      await orders.sendMessage(
        'o1',
        from: ChatSide.customer,
        uid: 'u',
        id: 'm1',
        text: 'Hi',
      );
      expect(orders.messages['o1'], hasLength(1));
      expect(o1().storeUnread, 1);
      expect(orders.sentIds, ['m1', 'm1']);
    });

    test('a closed chat refuses and writes nothing', () async {
      orders.storeSets('o1', {'status': 'pickedUp'});
      await expectLater(
        orders.sendMessage(
          'o1',
          from: ChatSide.customer,
          uid: 'u',
          id: 'm1',
          text: 'Hi',
        ),
        failsWith(chatClosedMessage),
      );
      expect(orders.messages['o1'], isNull);
    });

    test('a status change after a message still goes through', () async {
      final seen = o1();
      orders.otherSideSends('o1', ChatSide.customer, "I'm here");
      await orders.change(seen, seen.startPreparingChange());
      expect(orders.placed['o1']!['status'], 'preparing');
    });
  });
}
