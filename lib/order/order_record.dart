import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'order_draft.dart';

/// Where a sent order is: sent → confirmed → preparing → ready → pickedUp;
/// or it ends declined (by the store) or cancelled (by the customer).
enum OrderStatus {
  sent,
  confirmed,
  preparing,
  ready,
  pickedUp,
  declined,
  cancelled,
}

/// Where its GCash payment is: due → checking (receipt sent) → received;
/// or rejected (the store couldn't find it), then checking again.
enum PaymentState { due, checking, received, rejected }

/// Orders that aren't finished yet.
const currentStatuses = {
  OrderStatus.sent,
  OrderStatus.confirmed,
  OrderStatus.preparing,
  OrderStatus.ready,
};

/// Orders whose chat is open: the store has taken the order on, and the
/// customer hasn't collected it yet.
const chatStatuses = {
  OrderStatus.confirmed,
  OrderStatus.preparing,
  OrderStatus.ready,
};

/// The longest decline reason or payment note, in characters.
const maxReasonLength = 120;

const _codeLetters = 'ABCDEFGHJKLMNPQRSTUVWXYZ'; // no I or O

/// The code a customer shows at the counter: one letter and three digits
/// ("C614"), worked out from the order id so every phone agrees.
String pickupCode(String orderId) {
  // FNV-1a, 32-bit, over the id's UTF-16 code units.
  var h = 0x811c9dc5;
  for (final c in orderId.codeUnits) {
    h ^= c;
    // h * 0x01000193 mod 2^32, split so no step goes past 2^53 (exact on
    // the web too).
    h = (h * 0x193 + ((h << 24) & 0xFFFFFFFF)) & 0xFFFFFFFF;
  }
  final digits = ((h ~/ 24) % 1000).toString().padLeft(3, '0');
  return '${_codeLetters[h % 24]}$digits';
}

/// One line of a sent order, as it was priced then.
@immutable
class OrderItem {
  const OrderItem({
    required this.productId,
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.lineTotal,
    this.note = '',
    this.size,
    this.choices = const [],
    this.addons = const [],
  });

  final String productId;
  final String name;
  final int qty;
  final int unitPrice;
  final int lineTotal;
  final String note;

  /// In the group 'Size'.
  final ChosenOption? size;
  final List<ChosenOption> choices;
  final List<ChosenOption> addons;
}

/// A sent order, read from `orders/{id}`.
@immutable
class OrderRecord {
  const OrderRecord._({
    required this.id,
    required this.uid,
    required this.storeId,
    required this.storeName,
    required this.customerName,
    required this.customerPhone,
    required this.items,
    required this.total,
    required this.asap,
    required this.pickupAt,
    required this.status,
    required this.payment,
    required this.paymentRef,
    required this.paymentNote,
    required this.reason,
    required this.createdAt,
    required this.updatedAt,
    required this.chatCount,
    required this.customerUnread,
    required this.storeUnread,
  });

  /// Reads an order document; never throws. A part-1 order (no `payment`)
  /// reads as due, an unknown status as sent.
  factory OrderRecord.fromMap(String id, Map<String, dynamic> data) {
    final customer = data['customer'];
    final pickup = data['pickup'];
    final at = pickup is Map ? pickup['at'] : null;
    final payment = data['payment'];
    final items = data['items'];
    final chat = data['chat'];
    return OrderRecord._(
      id: id,
      uid: _string(data['uid']),
      storeId: _string(data['storeId']),
      storeName: _string(data['storeName']),
      customerName: customer is Map ? _string(customer['name']) : '',
      customerPhone: customer is Map ? _string(customer['phone']) : '',
      items: [
        if (items is List)
          for (final item in items) ?_item(item),
      ],
      total: _int(data['total']),
      asap: pickup is Map && pickup['asap'] == true,
      pickupAt: at is Timestamp
          ? at.toDate().toUtc()
          : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      status:
          OrderStatus.values.asNameMap()[data['status']] ?? OrderStatus.sent,
      payment: payment is Map
          ? PaymentState.values.asNameMap()[payment['state']] ??
                PaymentState.due
          : PaymentState.due,
      paymentRef: payment is Map ? _stringOrNull(payment['ref']) : null,
      paymentNote: payment is Map ? _stringOrNull(payment['note']) : null,
      reason: _stringOrNull(data['reason']),
      createdAt: _time(data['createdAt']),
      updatedAt: _time(data['updatedAt']),
      chatCount: _count(chat, 'count'),
      customerUnread: _count(chat, 'customerUnread'),
      storeUnread: _count(chat, 'storeUnread'),
    );
  }

  final String id;
  final String uid;
  final String storeId;
  final String storeName;
  final String customerName;
  final String customerPhone;
  final List<OrderItem> items;

  /// Whole pesos.
  final int total;
  final bool asap;
  final DateTime pickupAt;
  final OrderStatus status;
  final PaymentState payment;

  /// The GCash reference number the customer gave, if any.
  final String? paymentRef;

  /// Why the store couldn't find the payment (when rejected).
  final String? paymentNote;

  /// Why the store declined the order.
  final String? reason;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// How many chat messages the order has (`chat.count`); 0 before any.
  final int chatCount;

  /// Messages from the store the customer hasn't opened.
  final int customerUnread;

  /// Messages from the customer the store hasn't opened.
  final int storeUnread;

  String get code => pickupCode(id);

  /// How many items, counting quantities.
  int get itemCount => items.fold<int>(0, (soFar, i) => soFar + i.qty);

  bool get isCurrent => currentStatuses.contains(status);

  /// The customer may cancel until the store confirms the payment.
  bool get canCancel => status == OrderStatus.sent;

  /// The customer may send (or send again) a receipt.
  bool get canPay =>
      status == OrderStatus.sent &&
      (payment == PaymentState.due || payment == PaymentState.rejected);

  /// The customer and the store can write to each other: from Payment
  /// confirmed until the order is picked up (or declined).
  bool get chatOpen => chatStatuses.contains(status);

  /// There's a chat to show: open now, or closed with messages to read back.
  bool get hasChat => chatOpen || chatCount > 0;

  /// Which of the five steps is current: Sent 0 … Picked up 4; -1 for a
  /// declined or cancelled order.
  int get stepIndex => switch (status) {
    OrderStatus.sent => 0,
    OrderStatus.confirmed => 1,
    OrderStatus.preparing => 2,
    OrderStatus.ready => 3,
    OrderStatus.pickedUp => 4,
    OrderStatus.declined || OrderStatus.cancelled => -1,
  };

  /// The status as the customer's lists show it.
  String get customerChip => switch (status) {
    OrderStatus.sent => switch (payment) {
      PaymentState.checking => 'Checking payment',
      PaymentState.rejected => 'Payment not found',
      _ => 'Waiting for payment',
    },
    _ => _laterChip,
  };

  /// The status as the store's board shows it: a receipt waiting is "Check
  /// payment".
  String get storeChip => switch (status) {
    OrderStatus.sent => switch (payment) {
      PaymentState.checking => 'Check payment',
      PaymentState.rejected => 'Payment not found',
      _ => 'Waiting for payment',
    },
    _ => _laterChip,
  };

  String get _laterChip => switch (status) {
    OrderStatus.confirmed => 'Payment confirmed',
    OrderStatus.preparing => 'Preparing',
    OrderStatus.ready => 'Ready for pickup',
    OrderStatus.pickedUp => 'Picked up',
    OrderStatus.declined => 'Declined',
    OrderStatus.cancelled => 'Cancelled',
    OrderStatus.sent => 'Waiting for payment',
  };

  /// The tracking screen's first line.
  String get headline => switch (status) {
    OrderStatus.sent => 'Order sent to $storeName',
    OrderStatus.confirmed => '$storeName confirmed your payment',
    OrderStatus.preparing => '$storeName is preparing your order',
    OrderStatus.ready => 'Ready for pickup at $storeName',
    OrderStatus.pickedUp => 'Picked up from $storeName',
    OrderStatus.declined => 'Declined by $storeName',
    OrderStatus.cancelled => 'You cancelled this order.',
  };

  // The changes each tap makes. The repository adds `updatedAt`.

  /// The customer sent their receipt, with the GCash reference if given.
  Map<String, Object?> sendProofChange(String? ref) => {
    'payment': {'state': 'checking', 'ref': ?ref},
  };

  Map<String, Object?> cancelChange() => {'status': 'cancelled'};

  /// The store found the payment: paid, and the order is taken on.
  Map<String, Object?> confirmPaymentChange() => {
    'status': 'confirmed',
    'payment': {'state': 'received', 'ref': ?paymentRef},
  };

  /// The store couldn't find the payment, and says why.
  Map<String, Object?> rejectPaymentChange(String note) => {
    'payment': {'state': 'rejected', 'ref': ?paymentRef, 'note': _clip(note)},
  };

  Map<String, Object?> startPreparingChange() => {'status': 'preparing'};

  Map<String, Object?> readyChange() => {'status': 'ready'};

  Map<String, Object?> pickedUpChange() => {'status': 'pickedUp'};

  Map<String, Object?> declineChange(String reason) => {
    'status': 'declined',
    'reason': _clip(reason),
  };
}

/// Which receipt [order] has: it changes only while the order is sent (a
/// receipt sent again after "Payment not found"), so any change then asks
/// for it again; once the store has moved the order on, the receipt can't
/// change (firestore.rules), so status steps don't download it again.
String receiptKey(OrderRecord order) => order.status == OrderStatus.sent
    ? '${order.id}/${order.payment.name}/'
          '${order.updatedAt?.microsecondsSinceEpoch}'
    : '${order.id}/settled';

/// The order still has [seen]'s status and payment state: nobody else has
/// moved it since.
bool stillAsSeen(OrderRecord seen, OrderRecord current) =>
    current.status == seen.status && current.payment == seen.payment;

/// Every order in [a] and [b] once, by id; an id in both keeps [a]'s copy.
List<OrderRecord> mergeOrders(List<OrderRecord> a, List<OrderRecord> b) {
  final ids = {for (final o in a) o.id};
  return [
    ...a,
    for (final o in b)
      if (!ids.contains(o.id)) o,
  ];
}

/// Trimmed and at most [maxReasonLength] characters; an empty one is a
/// mistake by the caller.
String _clip(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    throw ArgumentError.value(text, 'text', 'must not be empty');
  }
  if (trimmed.length <= maxReasonLength) return trimmed;
  var end = maxReasonLength;
  // Don't cut an emoji (a surrogate pair) in two.
  final last = trimmed.codeUnitAt(end - 1);
  if (last >= 0xD800 && last <= 0xDBFF) end--;
  return trimmed.substring(0, end);
}

OrderItem? _item(Object? value) {
  if (value is! Map) return null;
  final name = value['name'];
  final qty = value['qty'];
  if (name is! String || qty is! num) return null;
  final size = value['size'];
  return OrderItem(
    productId: _string(value['productId']),
    name: name,
    qty: qty.toInt(),
    unitPrice: _int(value['unitPrice']),
    lineTotal: _int(value['lineTotal']),
    note: _string(value['note']),
    size: size is Map && size['name'] is String
        ? ChosenOption('Size', size['name'] as String, _int(size['price']))
        : null,
    choices: _options(value['choices']),
    addons: _options(value['addons']),
  );
}

List<ChosenOption> _options(Object? value) => [
  if (value is List)
    for (final o in value)
      if (o is Map && o['group'] is String && o['name'] is String)
        ChosenOption(
          o['group'] as String,
          o['name'] as String,
          _int(o['price']),
        ),
];

String _string(Object? value) => value is String ? value : '';

String? _stringOrNull(Object? value) => value is String ? value : null;

int _int(Object? value) => value is num ? value.toInt() : 0;

/// A chat count from the order's `chat` map: 0 when missing, not a number,
/// or below 0.
int _count(Object? chat, String key) {
  final n = chat is Map ? _int(chat[key]) : 0;
  return n < 0 ? 0 : n;
}

DateTime? _time(Object? value) =>
    value is Timestamp ? value.toDate().toUtc() : null;
