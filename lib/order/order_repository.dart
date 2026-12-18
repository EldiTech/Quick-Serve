import 'dart:async';
import 'dart:io' show SocketException;
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import '../device/device_services.dart';
import '../firebase_options.dart';
import 'chat_message.dart';
import 'order_draft.dart';
import 'order_record.dart';

/// Said when a change to an order, a store or a menu didn't reach the server.
const notSavedMessage = 'Not saved. Check your connection and try again.';

/// Said when someone else moved the order first (the customer cancelled as
/// the store confirmed): nothing was changed.
const orderChangedMessage =
    'This order changed before your tap went through. It now shows the latest.';

/// Said when the receipt didn't upload.
const receiptNotSentMessage = 'Not sent. Check your connection and try again.';

/// What the customer is told when an order didn't go through.
const notSentMessage =
    'Not sent yet. Your order is saved. Check your connection and try again.';

/// What the customer is told when the server turned the order down (not a
/// connection problem: trying again as it is won't help).
const refusedMessage =
    "Not sent: the order wasn't accepted. It's still saved here. Log out "
    'and back in, then try again.';

/// The message for a failed send: refused, or (anything else) not sent.
String sendFailureMessage(Object error) => switch (error) {
  FirebaseException(code: 'permission-denied' || 'unauthenticated') =>
    refusedMessage,
  _ => notSentMessage,
};

/// Why an order couldn't be sent, worded for the customer.
class OrderException implements Exception {
  const OrderException(this.message);

  final String message;

  @override
  String toString() => 'OrderException($message)';
}

/// Where orders are sent.
abstract interface class OrderRepository {
  /// A new order id; works offline.
  String newOrderId();

  /// Sends the order [data] as `orders/{id}`, once. When that id was
  /// already sent (an earlier try that got through after all), nothing is
  /// written and the order as it was sent is returned; otherwise null.
  /// Fails with an [OrderException].
  Future<Map<String, dynamic>?> place(String id, Map<String, dynamic> data);

  /// The order, live; null when there's no such order.
  Stream<OrderRecord?> watchOrder(String id);

  /// The customer's orders, live: every current one, and the newest 50.
  Stream<List<OrderRecord>> watchMine(String uid);

  /// A store's orders, live: every current one, and every one changed
  /// since [since].
  Stream<List<OrderRecord>> watchStoreOrders(String storeId, DateTime since);

  /// Applies [change] (one of [OrderRecord]'s change maps) if the order is
  /// still as [seen] shows it, stamping `updatedAt`. Fails with an
  /// [OrderException]: [orderChangedMessage] when someone else moved it
  /// first, [notSavedMessage] when it didn't reach the server.
  Future<void> change(OrderRecord seen, Map<String, Object?> change);

  /// Stores the customer's GCash receipt for the order. Fails with an
  /// [OrderException] ([receiptNotSentMessage]).
  Future<void> uploadReceipt(String orderId, PickedImage picture);

  /// The order's receipt picture; null when there's none (or it can't be
  /// loaded).
  Future<Uint8List?> receipt(String orderId);

  /// A new id for a message in [orderId]'s chat; works offline. Made before
  /// sending, so trying again can never post the message twice.
  String newMessageId(String orderId);

  /// The order's chat, live: the newest 200 messages, oldest first.
  Stream<List<ChatMessage>> watchMessages(String orderId);

  /// Sends [text] from [from] (signed in as [uid]) as the message [id], once:
  /// when [id] was already saved (an earlier try that got through after
  /// all), nothing more is written. Moves the order's chat counts in the
  /// same transaction. Fails with an [OrderException]: [chatClosedMessage]
  /// when the order's chat isn't open (nothing written), [chatNotSentMessage]
  /// when it didn't reach the server.
  Future<void> sendMessage(
    String orderId, {
    required ChatSide from,
    required String uid,
    required String id,
    required String text,
  });

  /// [side] has read the order's chat, having seen [seenCount] messages: its
  /// unread count goes back to 0, unless more messages have come in by the
  /// time the mark arrives (then it is refused and they stay unread). Never
  /// throws; a failure is only logged (the count stays until the next message
  /// is read).
  Future<void> markChatRead(String orderId, ChatSide side, int seenCount);
}

/// Orders in the Firestore `orders` collection.
class FirestoreOrderRepository implements OrderRepository {
  FirestoreOrderRepository([FirebaseFirestore? db])
    : _db =
          db ??
          FirebaseFirestore.instanceFor(
            app: Firebase.app(),
            databaseId: firestoreDatabaseId,
          );

  final FirebaseFirestore _db;

  /// How long a send may take before the customer is told it didn't go.
  static const timeout = Duration(seconds: 15);

  CollectionReference<Map<String, dynamic>> get _orders =>
      _db.collection('orders');

  @override
  String newOrderId() => _orders.doc().id;

  @override
  Future<Map<String, dynamic>?> place(
    String id,
    Map<String, dynamic> data,
  ) async {
    final doc = _orders.doc(id);
    try {
      // A transaction, not a plain write: it needs the server, so an order
      // is never queued offline to arrive by itself later, and it checks
      // whether this id was already sent (a retry after a lost answer).
      return await _db
          .runTransaction<Map<String, dynamic>?>((tx) async {
            final existing = await tx.get(doc);
            if (existing.exists) return existing.data();
            tx.set(doc, {
              ...data,
              'createdAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
            });
            return null;
          })
          .timeout(timeout);
    } on FirebaseException catch (e) {
      debugPrint('Order not sent: ${e.code} ${e.message}');
      throw OrderException(sendFailureMessage(e));
    } on TimeoutException {
      throw const OrderException(notSentMessage);
    } on SocketException {
      throw const OrderException(notSentMessage);
    }
  }

  static List<OrderRecord> _records(QuerySnapshot<Map<String, dynamic>> snap) =>
      [for (final d in snap.docs) OrderRecord.fromMap(d.id, d.data())];

  /// Both queries' orders as one list, once both have answered, then on
  /// every change to either. Errors are passed on.
  static Stream<List<OrderRecord>> _merged(
    Query<Map<String, dynamic>> current,
    Query<Map<String, dynamic>> recent,
  ) {
    late final StreamController<List<OrderRecord>> controller;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? first;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? second;
    List<OrderRecord>? a;
    List<OrderRecord>? b;
    void emit() {
      if (a case final a? when b != null) controller.add(mergeOrders(a, b!));
    }

    controller = StreamController<List<OrderRecord>>(
      onListen: () {
        first = current.snapshots().listen((snap) {
          a = _records(snap);
          emit();
        }, onError: controller.addError);
        second = recent.snapshots().listen((snap) {
          b = _records(snap);
          emit();
        }, onError: controller.addError);
      },
      onCancel: () async {
        await first?.cancel();
        await second?.cancel();
      },
    );
    return controller.stream;
  }

  static const _current = ['sent', 'confirmed', 'preparing', 'ready'];

  @override
  Stream<OrderRecord?> watchOrder(String id) => _orders
      .doc(id)
      .snapshots()
      .map(
        (snap) => switch (snap.data()) {
          final data? when snap.exists => OrderRecord.fromMap(snap.id, data),
          _ => null,
        },
      );

  @override
  Stream<List<OrderRecord>> watchMine(String uid) {
    final mine = _orders.where('uid', isEqualTo: uid);
    return _merged(
      mine.where('status', whereIn: _current),
      mine.orderBy('createdAt', descending: true).limit(50),
    );
  }

  @override
  Stream<List<OrderRecord>> watchStoreOrders(String storeId, DateTime since) {
    final store = _orders.where('storeId', isEqualTo: storeId);
    return _merged(
      store.where('status', whereIn: _current),
      store.where(
        'updatedAt',
        isGreaterThanOrEqualTo: Timestamp.fromDate(since),
      ),
    );
  }

  @override
  Future<void> change(OrderRecord seen, Map<String, Object?> change) async {
    final doc = _orders.doc(seen.id);
    final bool moved;
    try {
      // A transaction: it needs the server (nothing is queued offline), and
      // it re-reads the order, so a tap on an order someone else has just
      // moved changes nothing.
      moved = await _db
          .runTransaction<bool>((tx) async {
            final snap = await tx.get(doc);
            final data = snap.data();
            if (!snap.exists || data == null) return true;
            if (!stillAsSeen(seen, OrderRecord.fromMap(snap.id, data))) {
              return true;
            }
            tx.update(doc, {
              ...change,
              'updatedAt': FieldValue.serverTimestamp(),
            });
            return false;
          })
          .timeout(timeout);
    } on FirebaseException catch (e) {
      debugPrint('Order not changed: ${e.code} ${e.message}');
      throw const OrderException(notSavedMessage);
    } on TimeoutException {
      throw const OrderException(notSavedMessage);
    } on SocketException {
      throw const OrderException(notSavedMessage);
    }
    if (moved) throw const OrderException(orderChangedMessage);
  }

  DocumentReference<Map<String, dynamic>> _receiptDoc(String orderId) =>
      _orders.doc(orderId).collection('files').doc('receipt');

  @override
  Future<void> uploadReceipt(String orderId, PickedImage picture) async {
    try {
      await _db
          .runTransaction<void>((tx) async {
            await tx.get(_orders.doc(orderId));
            tx.set(_receiptDoc(orderId), {
              'data': Blob(picture.jpeg),
              'type': 'image/jpeg',
              'w': picture.width,
              'h': picture.height,
              'createdAt': FieldValue.serverTimestamp(),
            });
          })
          .timeout(timeout);
    } on Object catch (e) {
      debugPrint('Receipt not sent: $e');
      throw const OrderException(receiptNotSentMessage);
    }
  }

  /// Read afresh each time: a customer may send a new receipt after the
  /// store couldn't find the payment, and the store must see that one.
  @override
  Future<Uint8List?> receipt(String orderId) async {
    try {
      final snap = await _receiptDoc(orderId).get().timeout(timeout);
      final data = snap.data()?['data'];
      return data is Blob ? data.bytes : null;
    } on Object catch (e) {
      debugPrint('Receipt not loaded: $e');
      return null;
    }
  }

  CollectionReference<Map<String, dynamic>> _messages(String orderId) =>
      _orders.doc(orderId).collection('messages');

  @override
  String newMessageId(String orderId) => _messages(orderId).doc().id;

  @override
  Stream<List<ChatMessage>> watchMessages(String orderId) => _messages(orderId)
      .orderBy('createdAt', descending: true)
      .limit(200)
      .snapshots()
      .map(
        (snap) => [
          for (final d in snap.docs.reversed)
            ChatMessage.fromMap(d.id, d.data()),
        ],
      );

  @override
  Future<void> sendMessage(
    String orderId, {
    required ChatSide from,
    required String uid,
    required String id,
    required String text,
  }) async {
    final order = _orders.doc(orderId);
    final message = _messages(orderId).doc(id);
    final bool sent;
    try {
      // A transaction: it needs the server (nothing waits offline to arrive
      // by itself later), it re-reads the order so no message lands after
      // the chat has closed, and it checks whether this id already got
      // through (a retry after a lost answer).
      sent = await _db
          .runTransaction<bool>((tx) async {
            final saved = await tx.get(message);
            final snap = await tx.get(order);
            if (saved.exists) return true;
            final data = snap.data();
            if (!snap.exists || data == null) return false;
            final record = OrderRecord.fromMap(snap.id, data);
            if (!record.chatOpen) return false;
            tx.set(message, {
              'from': from.name,
              'uid': uid,
              'text': text,
              'createdAt': FieldValue.serverTimestamp(),
            });
            tx.update(order, chatBump(record, from, id));
            return true;
          })
          .timeout(timeout);
    } on FirebaseException catch (e) {
      debugPrint('Message not sent: ${e.code} ${e.message}');
      throw const OrderException(chatNotSentMessage);
    } on TimeoutException {
      throw const OrderException(chatNotSentMessage);
    } on SocketException {
      throw const OrderException(chatNotSentMessage);
    }
    if (!sent) throw const OrderException(chatClosedMessage);
  }

  /// A plain update, not a transaction: offline it waits and goes later.
  /// It carries the count it saw, so if a newer message got in first the
  /// rules refuse it and that message stays unread.
  @override
  Future<void> markChatRead(
    String orderId,
    ChatSide side,
    int seenCount,
  ) async {
    try {
      await _orders
          .doc(orderId)
          .update(chatReadChange(side, seenCount))
          .timeout(timeout);
    } on Object catch (e) {
      debugPrint('Chat not marked read: $e');
    }
  }
}

/// Used where Firebase isn't set up: nothing can be sent.
class UnavailableOrderRepository implements OrderRepository {
  const UnavailableOrderRepository();

  static const _letters =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';

  @override
  String newOrderId() {
    final random = Random.secure();
    return String.fromCharCodes([
      for (var i = 0; i < 20; i++)
        _letters.codeUnitAt(random.nextInt(_letters.length)),
    ]);
  }

  @override
  Future<Map<String, dynamic>?> place(
    String id,
    Map<String, dynamic> data,
  ) async => throw const OrderException("Ordering isn't available right now.");

  @override
  Stream<OrderRecord?> watchOrder(String id) => Stream.value(null);

  @override
  Stream<List<OrderRecord>> watchMine(String uid) => Stream.value(const []);

  @override
  Stream<List<OrderRecord>> watchStoreOrders(String storeId, DateTime since) =>
      Stream.value(const []);

  @override
  Future<void> change(OrderRecord seen, Map<String, Object?> change) async =>
      throw const OrderException(notSavedMessage);

  @override
  Future<void> uploadReceipt(String orderId, PickedImage picture) async =>
      throw const OrderException(receiptNotSentMessage);

  @override
  Future<Uint8List?> receipt(String orderId) async => null;

  @override
  String newMessageId(String orderId) => newOrderId();

  @override
  Stream<List<ChatMessage>> watchMessages(String orderId) =>
      Stream.value(const []);

  @override
  Future<void> sendMessage(
    String orderId, {
    required ChatSide from,
    required String uid,
    required String id,
    required String text,
  }) async => throw const OrderException(chatNotSentMessage);

  @override
  Future<void> markChatRead(
    String orderId,
    ChatSide side,
    int seenCount,
  ) async {}
}

/// Hands an [OrderRepository] down the tree; without one above it,
/// [OrderScope.of] gives [UnavailableOrderRepository].
class OrderScope extends InheritedWidget {
  const OrderScope({super.key, required this.repository, required super.child});

  final OrderRepository repository;

  static OrderRepository of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<OrderScope>()?.repository ??
      const UnavailableOrderRepository();

  @override
  bool updateShouldNotify(OrderScope oldWidget) =>
      repository != oldWidget.repository;
}

Map<String, Object> _option(ChosenOption o) => {
  'group': o.group,
  'name': o.name,
  'price': o.price,
};

/// The `orders/{id}` document for [draft], priced from the live [lines]
/// (see [reprice]); the repository adds `createdAt` and `updatedAt`. Names
/// and prices are copied in, so the order reads the same if the menu
/// changes later. It starts sent, with the payment due.
Map<String, dynamic> orderData({
  required OrderDraft draft,
  required List<PricedLine> lines,
  required String uid,
  required String name,
  required String phone,
  required bool asap,
  required DateTime pickupAt,
  required bool termsAccepted,
}) {
  final items = [
    for (final p in lines)
      if (p.state == LineState.ok)
        <String, Object?>{
          'productId': p.line.productId,
          'name': p.line.name,
          'qty': p.line.qty,
          'unitPrice': p.unitPrice,
          'lineTotal': p.lineTotal,
          'note': p.line.note,
          'size': switch (p.live.size) {
            final s? => {'name': s.name, 'price': s.price},
            null => null,
          },
          'choices': [for (final c in p.live.choices) _option(c)],
          'addons': [for (final a in p.live.addons) _option(a)],
        },
  ];
  return {
    'uid': uid,
    'storeId': draft.storeId,
    'storeName': draft.storeName,
    'customer': {'name': name, 'phone': phone},
    'items': items,
    'total': pricedTotal(lines),
    'pickup': {'asap': asap, 'at': Timestamp.fromDate(pickupAt)},
    'termsAccepted': termsAccepted,
    'status': 'sent',
    'payment': {'state': 'due'},
  };
}
