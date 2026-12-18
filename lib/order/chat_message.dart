import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'order_record.dart';

/// Who wrote a chat message, and whose side a screen is on: the order's
/// customer, or its store.
enum ChatSide { customer, store }

/// The longest chat message, in UTF-16 code units: what the rules count, and
/// what the store website's text box counts.
const maxChatLength = 500;

/// Under a message that didn't reach the server. Tapping it sends it again.
const chatNotSentMessage = 'Not sent. Tap to try again.';

/// Under a message sent after the chat had closed. It can't be sent.
const chatClosedMessage = 'Not sent: this chat has closed.';

/// Under a message on its way.
const sendingLabel = 'Sending…';

/// A chat with no messages yet.
const chatEmptyText = 'No messages yet. Write one below.';

/// When the chat (or its order) can't be loaded.
const chatLoadErrorText = "Couldn't load the chat. Check your connection.";

/// One tap sends one of these.
const customerQuickReplies = ['On my way', "I'm here", 'Running late'];

/// One tap sends one of these.
const storeQuickReplies = [
  'Almost ready',
  'Running a little late',
  'One item is sold out. Is a swap okay?',
];

/// One message in an order's chat, read from
/// `orders/{orderId}/messages/{id}`.
@immutable
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.from,
    required this.uid,
    required this.text,
    this.sentAt,
  });

  /// Never throws: a `from` other than 'store' reads as the customer, text
  /// that isn't a string as ''.
  factory ChatMessage.fromMap(String id, Map<String, dynamic> data) {
    final uid = data['uid'];
    final text = data['text'];
    final at = data['createdAt'];
    return ChatMessage(
      id: id,
      from: data['from'] == 'store' ? ChatSide.store : ChatSide.customer,
      uid: uid is String ? uid : '',
      text: text is String ? text : '',
      sentAt: at is Timestamp ? at.toDate().toUtc() : null,
    );
  }

  final String id;
  final ChatSide from;

  /// Who sent it: the customer, or one of the store's owners.
  final String uid;
  final String text;

  /// When the server saved it.
  final DateTime? sentAt;
}

/// [raw] as it would be sent: trimmed. Null when blank or longer than
/// [maxChatLength]: such a message can't be sent, and is never cut short.
String? chatText(String raw) {
  final text = raw.trim();
  return text.isEmpty || text.length > maxChatLength ? null : text;
}

/// "1 new message", "3 new messages".
String unreadLabel(int n) => n == 1 ? '1 new message' : '$n new messages';

/// Why nobody can write in the chat of an order at [status]; '' while the
/// chat is open.
String closedChatLine(OrderStatus status) => switch (status) {
  OrderStatus.pickedUp => 'This chat closed when the order was picked up.',
  OrderStatus.declined => 'This chat closed when the order was declined.',
  OrderStatus.cancelled => 'This chat closed when the order was cancelled.',
  OrderStatus.sent => 'This chat opens once the payment is confirmed.',
  OrderStatus.confirmed || OrderStatus.preparing || OrderStatus.ready => '',
};

/// The messages [side] hasn't opened yet.
int unreadFor(OrderRecord order, ChatSide side) => switch (side) {
  ChatSide.customer => order.customerUnread,
  ChatSide.store => order.storeUnread,
};

/// Who [side] is talking to: the store, for the customer; the customer, by
/// name, for the store ("the customer" when there's no name).
String chatPartner(OrderRecord order, ChatSide side) {
  if (side == ChatSide.customer) return order.storeName;
  final name = order.customerName.trim();
  return name.isEmpty ? 'the customer' : name;
}

/// The button that opens the chat: "Chat with Drip & Co" while it's open,
/// "See chat" once it has closed.
String chatButtonLabel(OrderRecord order, ChatSide side) =>
    order.chatOpen ? 'Chat with ${chatPartner(order, side)}' : 'See chat';

/// What message [id] from [from] changes on the order, as field paths: one
/// more message, one more unread for the other side, and [id] as the last
/// message. Written in the same transaction as the message: the rules check
/// that every count matches the one message it names.
Map<String, Object> chatBump(OrderRecord order, ChatSide from, String id) => {
  'chat.count': order.chatCount + 1,
  ...switch (from) {
    ChatSide.customer => {'chat.storeUnread': order.storeUnread + 1},
    ChatSide.store => {'chat.customerUnread': order.customerUnread + 1},
  },
  'chat.last': id,
};

/// [side] has read the chat, having seen [seenCount] messages: its unread
/// count goes back to 0. The count goes with it, unchanged, so a mark that
/// lands after a newer message (sent offline, say) would lower it and is
/// refused, leaving the newer message unread.
Map<String, Object> chatReadChange(ChatSide side, int seenCount) => {
  switch (side) {
    ChatSide.customer => 'chat.customerUnread',
    ChatSide.store => 'chat.storeUnread',
  }: 0,
  'chat.count': seenCount,
};
