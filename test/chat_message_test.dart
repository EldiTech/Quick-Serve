import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickserve/order/chat_message.dart';
import 'package:quickserve/order/order_record.dart';

import 'support/sample_orders.dart';

OrderRecord _o(String status, [Map<String, Object?>? chat]) =>
    OrderRecord.fromMap('o1', sampleOrder(status: status, chat: chat));

void main() {
  test('an order with no chat map reads as no messages', () {
    final o = _o('confirmed');
    expect((o.chatCount, o.customerUnread, o.storeUnread), (0, 0, 0));
    expect((o.chatOpen, o.hasChat), (true, true));
  });

  test('counts come from the chat map; bad values read as 0', () {
    final o = _o('ready', {
      'count': 3,
      'customerUnread': 2,
      'storeUnread': 'x',
    });
    expect((o.chatCount, o.customerUnread, o.storeUnread), (3, 2, 0));
    expect(_o('ready', {'count': -4}).chatCount, 0);
  });

  test('the chat is open while confirmed, preparing or ready only', () {
    for (final s in OrderStatus.values) {
      expect(_o(s.name).chatOpen, chatStatuses.contains(s), reason: s.name);
    }
  });

  test('a finished order has a chat only if it had messages', () {
    expect(_o('pickedUp').hasChat, isFalse);
    expect(_o('pickedUp', {'count': 1}).hasChat, isTrue);
  });

  test('chatText trims; refuses blank and over 500 UTF-16 units', () {
    expect(chatText('  hi  '), 'hi');
    expect(chatText('   '), isNull);
    expect(chatText('a' * 500), hasLength(500));
    expect(chatText('a' * 501), isNull);
    expect(chatText('😀' * 250), hasLength(500));
    expect(chatText('😀' * 251), isNull);
  });

  test('the words', () {
    expect(unreadLabel(1), '1 new message');
    expect(unreadLabel(3), '3 new messages');
    expect(
      closedChatLine(OrderStatus.pickedUp),
      'This chat closed when the order was picked up.',
    );
    expect(
      closedChatLine(OrderStatus.declined),
      'This chat closed when the order was declined.',
    );
    expect(
      closedChatLine(OrderStatus.sent),
      'This chat opens once the payment is confirmed.',
    );
    expect(
      chatButtonLabel(_o('preparing'), ChatSide.customer),
      'Chat with Drip & Co',
    );
    expect(
      chatButtonLabel(_o('preparing'), ChatSide.store),
      'Chat with Ana Santos',
    );
    expect(
      chatButtonLabel(_o('pickedUp', {'count': 2}), ChatSide.store),
      'See chat',
    );
    final nameless = OrderRecord.fromMap('o1', {
      ...sampleOrder(status: 'ready'),
      'customer': {'name': '  ', 'phone': ''},
    });
    expect(chatPartner(nameless, ChatSide.store), 'the customer');
  });

  test("a message moves the count and the other side's unread by one", () {
    final o = _o('ready', {'count': 2, 'customerUnread': 1, 'storeUnread': 0});
    expect(chatBump(o, ChatSide.customer, 'm3'), {
      'chat.count': 3,
      'chat.storeUnread': 1,
      'chat.last': 'm3',
    });
    expect(chatBump(o, ChatSide.store, 'm3'), {
      'chat.count': 3,
      'chat.customerUnread': 2,
      'chat.last': 'm3',
    });
    expect(chatReadChange(ChatSide.customer, 4), {
      'chat.customerUnread': 0,
      'chat.count': 4,
    });
    expect(chatReadChange(ChatSide.store, 4), {
      'chat.storeUnread': 0,
      'chat.count': 4,
    });
    expect(unreadFor(o, ChatSide.customer), 1);
    expect(unreadFor(o, ChatSide.store), 0);
  });

  test('a message reads safely', () {
    final m = ChatMessage.fromMap('m1', {
      'from': 'store',
      'uid': 'u',
      'text': 'Hi',
      'createdAt': Timestamp.fromDate(DateTime.utc(2026, 12, 15, 6, 41)),
    });
    expect(
      (m.from, m.uid, m.text, m.sentAt),
      (ChatSide.store, 'u', 'Hi', DateTime.utc(2026, 12, 15, 6, 41)),
    );
    final odd = ChatMessage.fromMap('m2', {'from': 'robot', 'text': 3});
    expect(
      (odd.from, odd.uid, odd.text, odd.sentAt),
      (ChatSide.customer, '', '', null),
    );
  });
}
