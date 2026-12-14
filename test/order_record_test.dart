import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/order/order_record.dart';
import 'package:quickserve/order/pickup.dart';

/// An order as part 1 sent it: status sent, no payment, no updatedAt.
Map<String, dynamic> _part1({Map<String, dynamic> extra = const {}}) => {
  'uid': 'user1abc',
  'storeId': 'drip-and-co',
  'storeName': 'Drip & Co',
  'customer': {'name': 'Ana Santos', 'phone': '09171234567'},
  'items': [
    {
      'productId': 'latte',
      'name': 'Iced Latte',
      'qty': 1,
      'unitPrice': 98,
      'lineTotal': 98,
      'note': 'less ice',
      'size': {'name': 'Large', 'price': 98},
      'choices': [
        {'group': 'Sugar', 'name': '50%', 'price': 0},
      ],
      'addons': [
        {'group': 'Sinkers', 'name': 'Pearls', 'price': 10},
      ],
    },
    {
      'productId': 'rice',
      'name': 'Chicken Rice',
      'qty': 2,
      'unitPrice': 88,
      'lineTotal': 176,
      'note': '',
      'size': null,
      'choices': [],
      'addons': [],
    },
  ],
  'total': 274,
  'pickup': {
    'asap': false,
    'at': Timestamp.fromDate(DateTime.utc(2026, 12, 15, 6, 30)),
  },
  'termsAccepted': false,
  'status': 'sent',
  'createdAt': Timestamp.fromDate(DateTime.utc(2026, 12, 15, 2, 0)),
  ...extra,
};

OrderRecord _order({
  String status = 'sent',
  Map<String, Object?>? payment,
  String? reason,
}) => OrderRecord.fromMap(
  'order1',
  _part1(extra: {'status': status, 'payment': ?payment, 'reason': ?reason}),
);

void main() {
  group('pickup code', () {
    test('one letter and three digits from the order id', () {
      expect(pickupCode('order1'), 'C614');
      expect(pickupCode('order2'), 'R546');
      expect(pickupCode('o1'), 'P034');
    });

    test('never I or O, always three digits', () {
      final shape = RegExp(r'^[A-HJ-NP-Z]\d{3}$');
      for (var i = 0; i < 200; i++) {
        expect(pickupCode('id$i'), matches(shape), reason: 'id$i');
      }
    });
  });

  test('a part-1 order (no payment, no updatedAt) reads as waiting for '
      'payment', () {
    final o = OrderRecord.fromMap('order1', _part1());
    expect(o.id, 'order1');
    expect(o.code, 'C614');
    expect(o.uid, 'user1abc');
    expect(o.storeId, 'drip-and-co');
    expect(o.storeName, 'Drip & Co');
    expect(o.customerName, 'Ana Santos');
    expect(o.customerPhone, '09171234567');
    expect(o.total, 274);
    expect(o.itemCount, 3);
    expect(o.asap, isFalse);
    expect(o.pickupAt, DateTime.utc(2026, 12, 15, 6, 30));
    expect(o.createdAt, DateTime.utc(2026, 12, 15, 2, 0));
    expect(o.updatedAt, isNull);
    expect(o.status, OrderStatus.sent);
    expect(o.payment, PaymentState.due);
    expect(o.canPay, isTrue);
    expect(o.canCancel, isTrue);
    expect(o.isCurrent, isTrue);
    expect(o.customerChip, 'Waiting for payment');
    expect(o.stepIndex, 0);
  });

  test('every status: step, chips and headline', () {
    // (status, payment, step, customer chip, store chip, headline)
    const table = [
      (
        'sent',
        'due',
        0,
        'Waiting for payment',
        'Waiting for payment',
        'Order sent to Drip & Co',
      ),
      (
        'sent',
        'checking',
        0,
        'Checking payment',
        'Check payment',
        'Order sent to Drip & Co',
      ),
      (
        'sent',
        'rejected',
        0,
        'Payment not found',
        'Payment not found',
        'Order sent to Drip & Co',
      ),
      (
        'confirmed',
        'received',
        1,
        'Payment confirmed',
        'Payment confirmed',
        'Drip & Co confirmed your payment',
      ),
      (
        'preparing',
        'received',
        2,
        'Preparing',
        'Preparing',
        'Drip & Co is preparing your order',
      ),
      (
        'ready',
        'received',
        3,
        'Ready for pickup',
        'Ready for pickup',
        'Ready for pickup at Drip & Co',
      ),
      (
        'pickedUp',
        'received',
        4,
        'Picked up',
        'Picked up',
        'Picked up from Drip & Co',
      ),
      (
        'declined',
        'checking',
        -1,
        'Declined',
        'Declined',
        'Declined by Drip & Co',
      ),
      (
        'cancelled',
        'due',
        -1,
        'Cancelled',
        'Cancelled',
        'You cancelled this order.',
      ),
    ];
    for (final (status, payment, step, customer, store, headline) in table) {
      final o = _order(status: status, payment: {'state': payment});
      final what = '$status + $payment';
      expect(o.stepIndex, step, reason: what);
      expect(o.customerChip, customer, reason: what);
      expect(o.storeChip, store, reason: what);
      expect(o.headline, headline, reason: what);
    }
  });

  test('who can do what in each state', () {
    final checking = _order(payment: {'state': 'checking'});
    expect(checking.canPay, isFalse);
    expect(checking.canCancel, isTrue);
    final rejected = _order(payment: {'state': 'rejected', 'note': 'x'});
    expect(rejected.canPay, isTrue);
    final confirmed = _order(
      status: 'confirmed',
      payment: {'state': 'received'},
    );
    expect(confirmed.canPay, isFalse);
    expect(confirmed.canCancel, isFalse);
    expect(confirmed.isCurrent, isTrue);
    expect(_order(status: 'ready').isCurrent, isTrue);
    expect(_order(status: 'pickedUp').isCurrent, isFalse);
    expect(_order(status: 'declined').isCurrent, isFalse);
    expect(_order(status: 'cancelled').isCurrent, isFalse);
    expect(_order(status: 'cancelled').canPay, isFalse);
  });

  group('change maps', () {
    test('send proof, with and without a reference', () {
      final o = _order();
      expect(o.sendProofChange('123'), {
        'payment': {'state': 'checking', 'ref': '123'},
      });
      expect(o.sendProofChange(null), {
        'payment': {'state': 'checking'},
      });
    });

    test('cancel and the store moves', () {
      final o = _order();
      expect(o.cancelChange(), {'status': 'cancelled'});
      expect(o.startPreparingChange(), {'status': 'preparing'});
      expect(o.readyChange(), {'status': 'ready'});
      expect(o.pickedUpChange(), {'status': 'pickedUp'});
    });

    test('confirming keeps the reference', () {
      final withRef = _order(payment: {'state': 'checking', 'ref': '123'});
      expect(withRef.confirmPaymentChange(), {
        'status': 'confirmed',
        'payment': {'state': 'received', 'ref': '123'},
      });
      final noRef = _order(payment: {'state': 'checking'});
      expect(noRef.confirmPaymentChange(), {
        'status': 'confirmed',
        'payment': {'state': 'received'},
      });
    });

    test('rejecting keeps the reference and adds the trimmed note', () {
      final o = _order(payment: {'state': 'checking', 'ref': '123'});
      expect(o.rejectPaymentChange('  not in GCash  '), {
        'payment': {'state': 'rejected', 'ref': '123', 'note': 'not in GCash'},
      });
      final long = o.rejectPaymentChange('x' * 130);
      expect(((long['payment'] as Map)['note'] as String).length, 120);
      expect(() => o.rejectPaymentChange(''), throwsArgumentError);
    });

    test('declining needs a reason', () {
      final o = _order(status: 'confirmed');
      expect(o.declineChange(' Too busy '), {
        'status': 'declined',
        'reason': 'Too busy',
      });
      expect(() => o.declineChange('   '), throwsArgumentError);
      final long = o.declineChange('y' * 121);
      expect((long['reason'] as String).length, 120);
    });
  });

  group('fromMap', () {
    test('items: junk skipped, size, choices, add-ons and note read', () {
      final o = OrderRecord.fromMap(
        'o1',
        _part1(
          extra: {
            'items': [
              'junk',
              {'name': 'No qty'},
              {
                'name': 'Iced Latte',
                'qty': 1,
                'unitPrice': 98,
                'lineTotal': 98,
                'size': {'name': 'Large', 'price': 98},
              },
            ],
          },
        ),
      );
      expect(o.items, hasLength(1));
      final item = o.items.single;
      expect(item.name, 'Iced Latte');
      expect(item.qty, 1);
      expect(item.unitPrice, 98);
      expect(item.lineTotal, 98);
      expect(item.size, const ChosenOption('Size', 'Large', 98));
      expect(item.choices, isEmpty);
      expect(item.addons, isEmpty);
      expect(item.note, '');

      final full = OrderRecord.fromMap('order1', _part1()).items.first;
      expect(full.productId, 'latte');
      expect(full.note, 'less ice');
      expect(full.choices, [const ChosenOption('Sugar', '50%', 0)]);
      expect(full.addons, [const ChosenOption('Sinkers', 'Pearls', 10)]);
    });

    test('an unknown status reads as sent', () {
      expect(_order(status: 'weird').status, OrderStatus.sent);
    });

    test('payment: not a map or an unknown state reads as due; ref, note '
        'and reason are read', () {
      final notMap = OrderRecord.fromMap(
        'o1',
        _part1(extra: {'payment': 'paid'}),
      );
      expect(notMap.payment, PaymentState.due);
      expect(_order(payment: {'state': 'gone'}).payment, PaymentState.due);
      final rejected = _order(
        payment: {'state': 'rejected', 'ref': '123', 'note': 'Amount was ₱100'},
      );
      expect(rejected.payment, PaymentState.rejected);
      expect(rejected.paymentRef, '123');
      expect(rejected.paymentNote, 'Amount was ₱100');
      final declined = _order(status: 'declined', reason: 'Too busy');
      expect(declined.reason, 'Too busy');
      expect(_order().paymentRef, isNull);
      expect(_order().reason, isNull);
    });

    test('updatedAt is read; a missing pickup time is the epoch', () {
      final o = OrderRecord.fromMap('o1', {
        'status': 'sent',
        'updatedAt': Timestamp.fromDate(DateTime.utc(2026, 12, 15, 5, 7)),
      });
      expect(o.updatedAt, DateTime.utc(2026, 12, 15, 5, 7));
      expect(o.pickupAt, DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));
      expect(o.storeName, '');
      expect(o.items, isEmpty);
      expect(o.total, 0);
    });
  });

  test('stillAsSeen: same status and payment state', () {
    final checking = _order(payment: {'state': 'checking'});
    expect(
      stillAsSeen(checking, _order(payment: {'state': 'checking'})),
      isTrue,
    );
    expect(stillAsSeen(checking, _order(payment: {'state': 'due'})), isFalse);
    expect(
      stillAsSeen(
        checking,
        _order(status: 'cancelled', payment: {'state': 'checking'}),
      ),
      isFalse,
    );
  });

  test('mergeOrders: every id once, the first list winning', () {
    final a = [
      OrderRecord.fromMap('o1', _part1(extra: {'status': 'confirmed'})),
      OrderRecord.fromMap('o2', _part1()),
    ];
    final b = [
      OrderRecord.fromMap('o1', _part1(extra: {'status': 'sent'})),
      OrderRecord.fromMap('o3', _part1()),
    ];
    final merged = mergeOrders(a, b);
    expect(merged.map((o) => o.id).toList()..sort(), ['o1', 'o2', 'o3']);
    expect(
      merged.firstWhere((o) => o.id == 'o1').status,
      OrderStatus.confirmed,
    );
  });

  group('pickup times', () {
    final now = DateTime.utc(2026, 12, 15, 2, 0); // Tue 10:00 in Manila

    test('pickupShort: today, tomorrow, later', () {
      expect(pickupShort(DateTime.utc(2026, 12, 15, 6, 30), now), '2:30 PM');
      expect(
        pickupShort(DateTime.utc(2026, 12, 16, 6, 30), now),
        'Tomorrow · 2:30 PM',
      );
      expect(
        pickupShort(DateTime.utc(2026, 12, 18, 6, 30), now),
        'Fri 18 Dec · 2:30 PM',
      );
    });

    test('pickupShort uses the Manila date near midnight', () {
      // Wed 00:15 in Manila is Tue 16:15 in UTC: tomorrow, not today.
      expect(
        pickupShort(DateTime.utc(2026, 12, 15, 16, 15), now),
        'Tomorrow · 12:15 AM',
      );
    });

    test('manilaMidnight and manilaDay', () {
      // Tue 00:30 in Manila.
      final early = DateTime.utc(2026, 12, 14, 16, 30);
      expect(manilaMidnight(early), DateTime.utc(2026, 12, 14, 16, 0));
      expect(manilaDay(early), DateTime.utc(2026, 12, 15));
    });

    test('pickupLabel: as soon as possible, or a day and time', () {
      expect(
        pickupLabel(
          asap: true,
          at: DateTime.utc(2026, 12, 15, 6, 45),
          now: now,
        ),
        'As soon as possible · about 2:45 PM',
      );
      expect(
        pickupLabel(
          asap: false,
          at: DateTime.utc(2026, 12, 16, 6, 30),
          now: now,
        ),
        'Tomorrow · 2:30 PM',
      );
    });
  });
}
