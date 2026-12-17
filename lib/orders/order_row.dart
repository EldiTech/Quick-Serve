import 'package:material_ui/material_ui.dart';

import '../chat/chat_parts.dart';
import '../order/order_bar.dart';
import '../order/order_record.dart';
import '../order/pickup.dart';
import '../stores/product_data.dart';
import '../theme/brand.dart';
import 'order_parts.dart';

/// One order in a list: "C614 · Drip & Co", "2 items · ₱186", the pickup
/// time and the status. Put it in a [SoftCard] with no padding, so a tap
/// ripples inside the card.
class OrderRow extends StatelessWidget {
  const OrderRow({
    super.key,
    required this.order,
    required this.now,
    this.onTap,
  });

  final OrderRecord order;

  /// For the pickup time: "2:30 PM" today, else with the day.
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final detail = Brand.text(14, weight: 700, color: Brand.slate);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${order.code} · ${order.storeName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Brand.text(16, weight: 900, color: Brand.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${itemCount(order.itemCount)} · ${pesos(order.total)}',
                      style: detail,
                    ),
                    Text(pickupShort(order.pickupAt, now), style: detail),
                    // Under the text, not beside it: beside it, the pickup
                    // time wrapped onto a second line.
                    const SizedBox(height: 8),
                    StatusChip(order.customerChip),
                    if (order.customerUnread > 0) ...[
                      const SizedBox(height: 6),
                      UnreadLine(order.customerUnread),
                    ],
                  ],
                ),
              ),
              if (onTap != null)
                const Icon(Icons.chevron_right_rounded, color: Brand.slate),
            ],
          ),
        ),
      ),
    );
  }
}
