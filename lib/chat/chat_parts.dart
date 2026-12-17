import 'package:material_ui/material_ui.dart';

import '../order/chat_message.dart';
import '../order/order_record.dart';
import '../theme/brand.dart';
import 'order_chat_screen.dart';

/// Opens the order's chat: "Chat with Drip & Co" while it's open, with the
/// messages [side] hasn't read on its icon; "See chat" once it has closed
/// with messages in it. Nothing before the chat opens.
class ChatButton extends StatelessWidget {
  const ChatButton({super.key, required this.order, required this.side});

  final OrderRecord order;
  final ChatSide side;

  @override
  Widget build(BuildContext context) {
    if (!order.hasChat) return const SizedBox.shrink();
    final unread = unreadFor(order, side);
    final label = chatButtonLabel(order, side);
    return FilledButton.tonalIcon(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => OrderChatScreen(orderId: order.id, side: side),
        ),
      ),
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        backgroundColor: Brand.skyLight,
        foregroundColor: Brand.navy,
      ),
      // The count is in the label for screen readers.
      icon: ExcludeSemantics(
        child: Badge(
          isLabelVisible: unread > 0,
          label: Text('$unread'),
          backgroundColor: Brand.bun,
          textColor: Brand.navyDark,
          child: const Icon(Icons.chat_bubble_outline_rounded),
        ),
      ),
      label: Text(
        label,
        semanticsLabel: unread > 0 ? '$label, ${unreadLabel(unread)}' : label,
      ),
    );
  }
}

/// "● 2 new messages" under an order in a list; nothing when all are read.
class UnreadLine extends StatelessWidget {
  const UnreadLine(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox.square(
          dimension: 8,
          child: DecoratedBox(
            decoration: BoxDecoration(color: Brand.bun, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            unreadLabel(count),
            style: Brand.text(14, weight: 800, color: Brand.royal),
          ),
        ),
      ],
    );
  }
}
