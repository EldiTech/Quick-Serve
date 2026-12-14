import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/order/order_repository.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';

import 'support/fake_orders.dart';

const _colors = [Color(0xFF3F74CC), Color(0xFF1D4FA3)];
const _store = Store(
  'Drip & Co',
  'Beverages',
  _colors,
  id: 'drip-and-co',
  addons: [Addon('Sinkers', 'Pearls', 10)],
);

void main() {
  test('the order document has exactly the agreed shape, at live prices', () {
    const draft = OrderDraft(
      storeId: 'drip-and-co',
      storeName: 'Drip & Co',
      orderId: 'o1',
      lines: [
        OrderLine(
          id: 'a',
          productId: 'latte',
          name: 'Iced Latte',
          basePrice: 89,
          size: ChosenOption('Size', 'Large', 98),
          choices: [ChosenOption('Sugar', '50%', 0)],
          addons: [ChosenOption('Sinkers', 'Pearls', 10)],
          note: 'less ice',
          qty: 2,
        ),
        OrderLine(id: 'b', productId: 'rice', name: 'Rice', basePrice: 88),
      ],
    );
    const menu = [
      Product(
        id: 'latte',
        name: 'Iced Latte',
        price: 89,
        sizes: [ProductSize('Large', 100)], // went up by 2
        choiceGroups: [
          ChoiceGroup(name: 'Sugar', options: [ChoiceOption('50%', 0)]),
        ],
      ),
      Product(id: 'rice', name: 'Rice', price: 88),
    ];
    final at = DateTime.utc(2026, 12, 15, 5, 30);
    final data = orderData(
      draft: draft,
      lines: reprice(draft, menu, _store),
      uid: 'u1',
      name: 'Ana Santos',
      phone: '09171234567',
      asap: true,
      pickupAt: at,
      termsAccepted: false,
    );
    expect(data.keys.toSet(), {
      'uid',
      'storeId',
      'storeName',
      'customer',
      'items',
      'total',
      'pickup',
      'termsAccepted',
      'status',
      'payment',
    });
    expect(data['status'], 'sent');
    expect(data['payment'], {'state': 'due'});
    expect(data['uid'], 'u1');
    expect(data['customer'], {'name': 'Ana Santos', 'phone': '09171234567'});
    final items = data['items'] as List;
    final first = items.first as Map;
    expect(first.keys.toSet(), {
      'productId',
      'name',
      'qty',
      'unitPrice',
      'lineTotal',
      'note',
      'size',
      'choices',
      'addons',
    });
    expect(first['unitPrice'], 110);
    expect(first['lineTotal'], 220);
    expect(first['size'], {'name': 'Large', 'price': 100});
    expect(first['choices'], [
      {'group': 'Sugar', 'name': '50%', 'price': 0},
    ]);
    expect(first['note'], 'less ice');
    expect((items.last as Map)['size'], isNull);
    expect(data['total'], 308);
    expect(data['pickup'], {'asap': true, 'at': Timestamp.fromDate(at)});
  });

  test('a refused order is told apart from a lost connection', () {
    FirebaseException failure(String code) =>
        FirebaseException(plugin: 'cloud_firestore', code: code);
    expect(sendFailureMessage(failure('permission-denied')), refusedMessage);
    expect(sendFailureMessage(failure('unauthenticated')), refusedMessage);
    expect(sendFailureMessage(failure('unavailable')), notSentMessage);
    expect(sendFailureMessage(Exception('anything else')), notSentMessage);
  });

  test('sending the same id twice keeps one order', () async {
    final orders = FakeOrderRepository();
    final id = orders.newOrderId();
    await orders.place(id, {'a': 1});
    await orders.place(id, {'a': 2});
    expect(orders.placed, {
      id: {'a': 1},
    });
    expect(orders.calls, 2);
  });

  test('without Firebase, sending says ordering is unavailable', () async {
    const orders = UnavailableOrderRepository();
    expect(orders.newOrderId(), hasLength(20));
    await expectLater(
      orders.place('x', const {}),
      throwsA(
        isA<OrderException>().having(
          (e) => e.message,
          'message',
          "Ordering isn't available right now.",
        ),
      ),
    );
  });
}
