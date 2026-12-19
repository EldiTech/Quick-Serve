import 'dart:typed_data';

import '../device/device_services.dart';
import '../order/chat_message.dart';
import '../order/order_record.dart';
import '../order/order_repository.dart';
import 'notifier.dart';

/// An [OrderRepository] that tells the notification server after an order is
/// placed or changed. Everything else passes straight through; chat and
/// receipts don't notify.
class NotifyingOrderRepository implements OrderRepository {
  const NotifyingOrderRepository(this._inner, this._notifier);

  final OrderRepository _inner;
  final Notifier _notifier;

  @override
  String newOrderId() => _inner.newOrderId();

  @override
  Future<Map<String, dynamic>?> place(
    String id,
    Map<String, dynamic> data,
  ) async {
    final existing = await _inner.place(id, data);
    // Also when an earlier try of this id got through: that try may not have
    // told the server, and the server's once-only claim stops a second
    // message.
    _notifier.orderChanged(id);
    return existing;
  }

  @override
  Stream<OrderRecord?> watchOrder(String id) => _inner.watchOrder(id);

  @override
  Stream<List<OrderRecord>> watchMine(String uid) => _inner.watchMine(uid);

  @override
  Stream<List<OrderRecord>> watchStoreOrders(String storeId, DateTime since) =>
      _inner.watchStoreOrders(storeId, since);

  @override
  Future<void> change(OrderRecord seen, Map<String, Object?> change) async {
    try {
      await _inner.change(seen, change);
    } on OrderException catch (e) {
      // A write that timed out may still land: tell the server anyway (the
      // notifier's delayed retry gives it time; the server refuses if
      // nothing changed). Not when someone else moved the order first.
      if (e.message == notSavedMessage) _notifier.orderChanged(seen.id);
      rethrow;
    }
    _notifier.orderChanged(seen.id);
  }

  @override
  Future<void> uploadReceipt(String orderId, PickedImage picture) =>
      _inner.uploadReceipt(orderId, picture);

  @override
  Future<Uint8List?> receipt(String orderId) => _inner.receipt(orderId);

  @override
  String newMessageId(String orderId) => _inner.newMessageId(orderId);

  @override
  Stream<List<ChatMessage>> watchMessages(String orderId) =>
      _inner.watchMessages(orderId);

  @override
  Future<void> sendMessage(
    String orderId, {
    required ChatSide from,
    required String uid,
    required String id,
    required String text,
  }) => _inner.sendMessage(orderId, from: from, uid: uid, id: id, text: text);

  @override
  Future<void> markChatRead(String orderId, ChatSide side, int seenCount) =>
      _inner.markChatRead(orderId, side, seenCount);
}
