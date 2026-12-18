import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:quickserve/device/device_services.dart';
import 'package:quickserve/order/chat_message.dart';
import 'package:quickserve/order/order_record.dart';
import 'package:quickserve/order/order_repository.dart';

/// Orders in memory, with the same contract as Firestore: one order per id,
/// failures as [OrderException]s, every watch giving the current value at
/// once and again after every change.
class FakeOrderRepository implements OrderRepository {
  FakeOrderRepository({DateTime Function()? clock})
    : clock = clock ?? (() => DateTime.utc(2026, 12, 15, 5, 7));

  /// Sent orders by id.
  final placed = <String, Map<String, dynamic>>{};

  /// Every attempt to send, including failed ones.
  var calls = 0;

  /// This many attempts fail before one goes through.
  var failNext = 0;

  /// This many attempts reach the store but report failure (an answer
  /// lost on the way back).
  var commitThenFail = 0;

  /// The next attempt throws something other than an [OrderException].
  var throwOther = false;

  /// While set and not complete, sends wait for it.
  Completer<void>? hold;

  /// The time changes are stamped with.
  DateTime Function() clock;

  /// Receipts sent, by order id.
  final receipts = <String, Uint8List>{};

  /// This many changes fail as if offline.
  var failChanges = 0;

  /// This many receipt uploads fail.
  var failUploads = 0;

  /// While set, every watch gives an error instead of orders.
  var failWatch = false;

  /// Every change attempted, and every upload attempted.
  var changeCalls = 0;
  var uploadCalls = 0;

  final _changes = StreamController<void>.broadcast(sync: true);
  var _next = 0;

  @override
  String newOrderId() => 'order${++_next}';

  @override
  Future<Map<String, dynamic>?> place(
    String id,
    Map<String, dynamic> data,
  ) async {
    calls++;
    if (hold case final hold?) await hold.future;
    if (throwOther) {
      throwOther = false;
      throw StateError('something unexpected');
    }
    if (failNext > 0) {
      failNext--;
      throw const OrderException(notSentMessage);
    }
    final existing = placed[id];
    if (existing != null) return existing;
    placed[id] = data;
    notify();
    if (commitThenFail > 0) {
      commitThenFail--;
      throw const OrderException(notSentMessage);
    }
    return null;
  }

  /// Seeds or replaces an order. With [notify] false, listeners don't hear
  /// of it until [notify] is called: a change from another phone that
  /// hasn't reached this one yet.
  void put(String id, Map<String, dynamic> data, {bool notify = true}) {
    placed[id] = data;
    if (notify) this.notify();
  }

  /// Sends every listener the current data.
  void notify() => _changes.add(null);

  /// A change made on the other side (the store, or the customer):
  /// top-level keys merged, stamped with [clock].
  void storeSets(String id, Map<String, Object?> change) {
    placed[id] = {
      ...placed[id]!,
      ...change,
      'updatedAt': Timestamp.fromDate(clock()),
    };
    notify();
  }

  OrderRecord _record(String id) => OrderRecord.fromMap(id, placed[id]!);

  Stream<T> _watch<T>(T Function() read) {
    late final StreamController<T> controller;
    StreamSubscription<void>? changes;
    void push() {
      if (failWatch) {
        controller.addError(StateError('offline'));
      } else {
        controller.add(read());
      }
    }

    controller = StreamController<T>(
      onListen: () {
        push();
        changes = _changes.stream.listen((_) => push());
      },
      // Not handing back the cancel's future: .first would then wait on the
      // real event loop, which a widget test's fake clock never turns.
      onCancel: () => unawaited(changes?.cancel()),
    );
    return controller.stream;
  }

  @override
  Stream<OrderRecord?> watchOrder(String id) =>
      _watch(() => placed.containsKey(id) ? _record(id) : null);

  @override
  Stream<List<OrderRecord>> watchMine(String uid) => _watch(
    () => [
      for (final id in placed.keys)
        if (placed[id]!['uid'] == uid) _record(id),
    ],
  );

  @override
  Stream<List<OrderRecord>> watchStoreOrders(String storeId, DateTime since) =>
      _watch(
        () => [
          for (final id in placed.keys)
            if (placed[id]!['storeId'] == storeId)
              if (_record(id) case final o
                  when o.isCurrent ||
                      (o.updatedAt != null && !o.updatedAt!.isBefore(since)))
                o,
        ],
      );

  @override
  Future<void> change(OrderRecord seen, Map<String, Object?> change) async {
    changeCalls++;
    if (failChanges > 0) {
      failChanges--;
      throw const OrderException(notSavedMessage);
    }
    final current = placed[seen.id];
    if (current == null || !stillAsSeen(seen, _record(seen.id))) {
      throw const OrderException(orderChangedMessage);
    }
    storeSets(seen.id, change);
  }

  @override
  Future<void> uploadReceipt(String orderId, PickedImage picture) async {
    uploadCalls++;
    if (failUploads > 0) {
      failUploads--;
      throw const OrderException(receiptNotSentMessage);
    }
    receipts[orderId] = picture.jpeg;
  }

  /// How many times a receipt was downloaded.
  var receiptLoads = 0;

  @override
  Future<Uint8List?> receipt(String orderId) async {
    receiptLoads++;
    return receipts[orderId];
  }

  // ---- Chat ----

  /// Chat messages by order id, in the order they were saved (the fake's
  /// clock doesn't move, so they're never sorted by time).
  final messages = <String, List<ChatMessage>>{};

  /// The id of every send attempt, in order.
  final sentIds = <String>[];

  /// This many sends fail as if offline: nothing is saved.
  var failSends = 0;

  /// This many sends are saved, then report failure (an answer lost on the
  /// way back). The connection dropped both ways: nobody here hears of the
  /// save until the next [notify].
  var sendCommitThenFail = 0;

  /// While set and not complete, sends wait for it.
  Completer<void>? sendHold;

  /// While set, read marks are counted but change nothing (refused, or
  /// never arriving).
  var failMarkRead = false;

  /// Every read mark attempted.
  var markReadCalls = 0;

  var _nextMessage = 0;

  @override
  String newMessageId(String orderId) => 'm${++_nextMessage}';

  @override
  Stream<List<ChatMessage>> watchMessages(String orderId) =>
      _watch(() => [...?messages[orderId]]);

  @override
  Future<void> sendMessage(
    String orderId, {
    required ChatSide from,
    required String uid,
    required String id,
    required String text,
  }) async {
    sentIds.add(id);
    if (sendHold case final hold?) await hold.future;
    if (failSends > 0) {
      failSends--;
      throw const OrderException(chatNotSentMessage);
    }
    if (messages[orderId]?.any((m) => m.id == id) ?? false) return;
    final data = placed[orderId];
    if (data == null || !OrderRecord.fromMap(orderId, data).chatOpen) {
      throw const OrderException(chatClosedMessage);
    }
    final lost = sendCommitThenFail > 0;
    _saveMessage(
      orderId,
      ChatMessage(id: id, from: from, uid: uid, text: text, sentAt: clock()),
      quiet: lost,
    );
    if (lost) {
      sendCommitThenFail--;
      throw const OrderException(chatNotSentMessage);
    }
  }

  /// The other phone sends [text] as [from]: saved at once, with the
  /// order's chat counts moved, as Firestore would.
  void otherSideSends(String orderId, ChatSide from, String text) =>
      _saveMessage(
        orderId,
        ChatMessage(
          id: newMessageId(orderId),
          from: from,
          uid: from == ChatSide.store
              ? 'owner'
              : placed[orderId]!['uid'] as String,
          text: text,
          sentAt: clock(),
        ),
      );

  void _saveMessage(String orderId, ChatMessage message, {bool quiet = false}) {
    final record = OrderRecord.fromMap(orderId, placed[orderId]!);
    (messages[orderId] ??= []).add(message);
    _applyChat(
      orderId,
      chatBump(record, message.from, message.id),
      quiet: quiet,
    );
  }

  /// Merges chat changes (field paths such as 'chat.count') into the order,
  /// leaving updatedAt alone, then tells every listener unless [quiet].
  void _applyChat(
    String orderId,
    Map<String, Object> change, {
    bool quiet = false,
  }) {
    final data = placed[orderId]!;
    final chat = <String, Object?>{
      if (data['chat'] case final Map<Object?, Object?> old)
        for (final MapEntry(:key, :value) in old.entries) '$key': value,
    };
    for (final MapEntry(:key, :value) in change.entries) {
      chat[key.substring('chat.'.length)] = value;
    }
    placed[orderId] = {...data, 'chat': chat};
    if (!quiet) notify();
  }

  @override
  Future<void> markChatRead(
    String orderId,
    ChatSide side,
    int seenCount,
  ) async {
    markReadCalls++;
    if (failMarkRead || !placed.containsKey(orderId)) return;
    // As the rules: a mark that saw fewer messages than there are is refused.
    if (OrderRecord.fromMap(orderId, placed[orderId]!).chatCount != seenCount) {
      return;
    }
    _applyChat(orderId, chatReadChange(side, seenCount));
  }
}
