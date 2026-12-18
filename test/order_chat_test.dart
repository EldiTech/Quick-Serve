import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/chat/chat_parts.dart';
import 'package:quickserve/chat/order_chat_screen.dart';
import 'package:quickserve/order/chat_message.dart';
import 'package:quickserve/order/order_record.dart';

import 'support/fake_accounts.dart';
import 'support/fake_orders.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

/// Order o1 (Ana's, from Drip & Co, paid) at [status], with its chat open
/// on [side]'s phone. Ana (user1abc) is signed in.
Future<FakeOrderRepository> _openChat(
  WidgetTester tester, {
  String status = 'preparing',
  Map<String, Object?>? chat,
  ChatSide side = ChatSide.customer,
  FakeOrderRepository? orders,
}) async {
  final repo = (orders ?? FakeOrderRepository())
    ..put('o1', _paid(status, chat: chat));
  await tester.pumpWidget(
    testApp(
      home: OrderChatScreen(orderId: 'o1', side: side),
      orders: repo,
      accounts: FakeAccountRepository.signedIn(),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

Map<String, dynamic> _paid(String status, {Map<String, Object?>? chat}) =>
    sampleOrder(
      status: status,
      payment: const {'state': 'received'},
      chat: chat,
    );

OrderRecord _o1(FakeOrderRepository orders) =>
    OrderRecord.fromMap('o1', orders.placed['o1']!);

/// Types [text] and taps Send (once it has turned on).
Future<void> _write(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
  await tester.tap(find.byTooltip('Send'));
  await tester.pumpAndSettle();
}

bool _sendOn(WidgetTester tester) =>
    tester
        .widget<IconButton>(
          find.ancestor(
            of: find.byTooltip('Send'),
            matching: find.byType(IconButton),
          ),
        )
        .onPressed !=
    null;

void main() {
  testWidgets('sending shows Sending…, then the message', (tester) async {
    final orders = await _openChat(tester)
      ..sendHold = Completer<void>();
    await tester.enterText(find.byType(TextField), 'Is parking free?');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    expect(find.text('Sending…'), findsOneWidget);
    // In the bubble only: sending cleared the field.
    expect(find.text('Is parking free?'), findsOneWidget);
    orders.sendHold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Sending…'), findsNothing);
    expect(find.text('Is parking free?'), findsOneWidget);
    expect(orders.messages['o1']!.single.from, ChatSide.customer);
  });

  testWidgets('the header names the other side and the order', (tester) async {
    await _openChat(tester);
    expect(find.text('Chat with Drip & Co'), findsOneWidget);
    expect(find.text('${pickupCode('o1')} · Preparing'), findsOneWidget);
  });

  testWidgets('a quick reply sends at once', (tester) async {
    final orders = await _openChat(tester);
    await tester.tap(find.text("I'm here"));
    await tester.pumpAndSettle();
    expect(orders.messages['o1']!.single.text, "I'm here");
  });

  testWidgets('the store sees its own quick replies and sends as the store', (
    tester,
  ) async {
    final orders = await _openChat(tester, side: ChatSide.store);
    expect(find.text('Chat with Ana Santos'), findsOneWidget);
    expect(find.text('Almost ready'), findsOneWidget);
    expect(find.text('On my way'), findsNothing);
    await tester.tap(find.text('Almost ready'));
    await tester.pumpAndSettle();
    expect(orders.messages['o1']!.single.from, ChatSide.store);
    expect(_o1(orders).customerUnread, 1);
  });

  testWidgets('on a 360-wide phone no quick reply runs off the screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (side, replies) in [
      (ChatSide.customer, customerQuickReplies),
      (ChatSide.store, storeQuickReplies),
    ]) {
      await _openChat(tester, side: side);
      for (final reply in replies) {
        final chip = tester.getRect(find.widgetWithText(ActionChip, reply));
        expect(chip.left, greaterThanOrEqualTo(0), reason: reply);
        expect(chip.right, lessThanOrEqualTo(360), reason: reply);
      }
    }
  });

  testWidgets('a new message from the other side is read aloud once; the '
      'ones there on opening, and my own, are not', (tester) async {
    final said = <String>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (message) async {
        if (message case {
          'type': 'announce',
          'data': {'message': final String m},
        }) {
          said.add(m);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(
            SystemChannels.accessibility,
            null,
          ),
    );
    final orders = FakeOrderRepository()..put('o1', _paid('preparing'));
    orders.otherSideSends('o1', ChatSide.store, 'Your order is in');
    await _openChat(tester, orders: orders);
    await _write(tester, 'On my way');
    expect(said, isEmpty);
    orders.otherSideSends('o1', ChatSide.store, 'Almost ready');
    await tester.pumpAndSettle();
    expect(said, ['Drip & Co: Almost ready']);
  });

  testWidgets('my messages sit right, theirs left, each with its time', (
    tester,
  ) async {
    final orders = await _openChat(tester);
    orders
      ..otherSideSends('o1', ChatSide.customer, 'Is parking free?')
      ..otherSideSends('o1', ChatSide.store, 'Yes, out front');
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('Is parking free?')).dx,
      greaterThan(400),
    );
    expect(tester.getCenter(find.text('Yes, out front')).dx, lessThan(400));
    // The fake saves at 1:07 PM in Manila; the screen's clock says today.
    expect(find.text('1:07 PM'), findsNWidgets(2));
  });

  testWidgets('a failed send keeps the words; Tap to try again sends them', (
    tester,
  ) async {
    final orders = await _openChat(tester)
      ..failSends = 1;
    await _write(tester, 'Hi');
    expect(find.text('Not sent. Tap to try again.'), findsOneWidget);
    expect(find.text('Hi'), findsOneWidget);
    await tester.tap(find.text('Not sent. Tap to try again.'));
    await tester.pumpAndSettle();
    expect(orders.messages['o1']!.single.text, 'Hi');
    expect(_o1(orders).storeUnread, 1);
    expect(find.text('Not sent. Tap to try again.'), findsNothing);
    expect(find.text('Hi'), findsOneWidget);
  });

  testWidgets('a lost answer, then Tap to try again, shows the message once', (
    tester,
  ) async {
    final orders = await _openChat(tester)
      ..sendCommitThenFail = 1;
    await _write(tester, 'Hi');
    expect(find.text('Not sent. Tap to try again.'), findsOneWidget);
    await tester.tap(find.text('Not sent. Tap to try again.'));
    await tester.pumpAndSettle();
    expect(orders.sentIds, ['m1', 'm1']);
    expect(find.text('Hi'), findsOneWidget);
    // The saved message reaches this phone.
    orders.notify();
    await tester.pumpAndSettle();
    expect(find.text('Hi'), findsOneWidget);
    expect(orders.messages['o1'], hasLength(1));
  });

  testWidgets('a lost answer that turns up later clears Not sent', (
    tester,
  ) async {
    final orders = await _openChat(tester)
      ..sendCommitThenFail = 1;
    await _write(tester, 'Hi');
    expect(find.text('Not sent. Tap to try again.'), findsOneWidget);
    // The saved message reaches this phone after all.
    orders.notify();
    await tester.pumpAndSettle();
    expect(find.text('Not sent. Tap to try again.'), findsNothing);
    expect(find.text('Hi'), findsOneWidget);
    expect(orders.sentIds, ['m1']);
  });

  testWidgets('a message sent as the chat closes says so and offers no retry', (
    tester,
  ) async {
    final orders = await _openChat(tester);
    // Picked up on the store's phone; this one hasn't heard yet.
    orders.put('o1', _paid('pickedUp'), notify: false);
    await _write(tester, 'Hi');
    expect(find.text('Not sent: this chat has closed.'), findsOneWidget);
    await tester.tap(find.text('Not sent: this chat has closed.'));
    await tester.pumpAndSettle();
    expect(orders.sentIds, hasLength(1));
    expect(orders.messages['o1'], isNull);
  });

  testWidgets('a Not sent message says the chat has closed once it closes', (
    tester,
  ) async {
    final orders = await _openChat(tester);
    orders.failSends = 1;
    await _write(tester, 'Hi');
    expect(find.text('Not sent. Tap to try again.'), findsOneWidget);
    orders.storeSets('o1', {'status': 'pickedUp'});
    await tester.pumpAndSettle();
    expect(find.text('Not sent. Tap to try again.'), findsNothing);
    expect(find.text('Not sent: this chat has closed.'), findsOneWidget);
    await tester.tap(find.text('Not sent: this chat has closed.'));
    await tester.pumpAndSettle();
    expect(orders.sentIds, hasLength(1));
  });

  testWidgets('a send that fails after the chat closed says it has closed', (
    tester,
  ) async {
    final orders = await _openChat(tester);
    final hold = orders.sendHold = Completer<void>();
    orders.failSends = 1; // refused, as the rules refuse a send after pickup
    await _write(tester, 'Hi');
    expect(find.text('Sending…'), findsOneWidget);
    orders.storeSets('o1', {'status': 'pickedUp'});
    await tester.pump();
    hold.complete();
    await tester.pumpAndSettle();
    expect(find.text('Not sent. Tap to try again.'), findsNothing);
    expect(find.text('Not sent: this chat has closed.'), findsOneWidget);
  });

  testWidgets(
    'the chat closes when the order is picked up; the messages stay',
    (tester) async {
      final orders = await _openChat(tester);
      orders.otherSideSends('o1', ChatSide.store, 'Almost ready');
      await tester.pumpAndSettle();
      orders.storeSets('o1', {'status': 'pickedUp'});
      await tester.pumpAndSettle();
      expect(
        find.text('This chat closed when the order was picked up.'),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
      expect(find.text("I'm here"), findsNothing);
      expect(find.text('Almost ready'), findsOneWidget);
    },
  );

  testWidgets('Send is off for blank text and over 500 characters', (
    tester,
  ) async {
    await _openChat(tester);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(_sendOn(tester), isFalse);
    await tester.enterText(find.byType(TextField), 'a' * 501);
    await tester.pump();
    expect(_sendOn(tester), isFalse);
    expect(find.text('501/500'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'a' * 500);
    await tester.pump();
    expect(_sendOn(tester), isTrue);
  });

  testWidgets('opening the chat marks it read', (tester) async {
    final orders = await _openChat(
      tester,
      chat: {'count': 2, 'customerUnread': 2},
    );
    expect(_o1(orders).customerUnread, 0);
    expect(orders.markReadCalls, 1);
  });

  testWidgets('with the app in the background a new message stays unread '
      'until the app is back', (tester) async {
    final orders = await _openChat(tester);
    // Through each step, as a phone goes.
    void goTo(List<AppLifecycleState> steps) {
      for (final step in steps) {
        tester.binding.handleAppLifecycleStateChanged(step);
      }
    }

    const away = [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ];
    const back = [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ];
    goTo(away);
    orders.otherSideSends('o1', ChatSide.store, 'Almost ready');
    await tester.pump();
    expect(_o1(orders).customerUnread, 1);
    goTo(back);
    await tester.pumpAndSettle();
    expect(_o1(orders).customerUnread, 0);
  });

  testWidgets('a failing read mark is tried once per new message', (
    tester,
  ) async {
    final orders = await _openChat(
      tester,
      chat: {'count': 1, 'customerUnread': 1},
      orders: FakeOrderRepository()..failMarkRead = true,
    );
    // The refused mark is undone, and the order is heard again, still
    // unread, again and again.
    for (var i = 0; i < 3; i++) {
      orders.notify();
      await tester.pump();
    }
    expect(orders.markReadCalls, 1);
    orders.otherSideSends('o1', ChatSide.store, 'Almost ready');
    await tester.pumpAndSettle();
    expect(orders.markReadCalls, 2);
  });

  testWidgets('a chat that fails to load offers Try again', (tester) async {
    final orders = await _openChat(
      tester,
      orders: FakeOrderRepository()..failWatch = true,
    );
    expect(
      find.text("Couldn't load the chat. Check your connection."),
      findsOneWidget,
    );
    orders.failWatch = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No messages yet. Write one below.'), findsOneWidget);
  });

  testWidgets(
    'the chat button: none before payment, a count while open, See chat after',
    (tester) async {
      final orders = FakeOrderRepository();
      Future<void> show(Map<String, dynamic> data) async {
        orders.put('o1', data);
        await tester.pumpWidget(
          testApp(
            home: Scaffold(
              body: ChatButton(
                order: OrderRecord.fromMap('o1', data),
                side: ChatSide.customer,
              ),
            ),
            orders: orders,
            accounts: FakeAccountRepository.signedIn(),
          ),
        );
      }

      await show(sampleOrder());
      expect(find.bySubtype<FilledButton>(), findsNothing);
      await show(_paid('preparing', chat: {'count': 2, 'customerUnread': 2}));
      expect(find.text('Chat with Drip & Co'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      await show(_paid('pickedUp'));
      expect(find.bySubtype<FilledButton>(), findsNothing);
      await show(_paid('pickedUp', chat: {'count': 3}));
      expect(find.text('See chat'), findsOneWidget);
      await tester.tap(find.text('See chat'));
      await tester.pumpAndSettle();
      expect(find.byType(OrderChatScreen), findsOneWidget);
    },
  );
}
