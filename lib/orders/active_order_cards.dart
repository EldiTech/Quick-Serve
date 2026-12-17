import 'package:material_ui/material_ui.dart';

import '../account/account.dart';
import '../chat/chat_parts.dart';
import '../common/clock.dart';
import '../order/order_record.dart';
import '../order/order_repository.dart';
import '../order/pickup.dart';
import '../theme/brand.dart';
import '../widgets/page_parts.dart';
import 'order_track_screen.dart';

/// How long a declined order stays on Home, so the customer sees why.
const _declinedShowsFor = Duration(hours: 24);

/// On Home, signed in: a card for each order that isn't finished, and for
/// any declined in the last day, soonest pickup first. Each opens the
/// order's screen. Nothing at all while loading, on an error, or for a
/// guest: Home has the rest of its page to show.
class ActiveOrderCards extends StatefulWidget {
  const ActiveOrderCards({super.key});

  @override
  State<ActiveOrderCards> createState() => _ActiveOrderCardsState();
}

class _ActiveOrderCardsState extends State<ActiveOrderCards> {
  OrderRepository? _repository;
  String? _uid;
  Stream<List<OrderRecord>>? _orders;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = OrderScope.of(context);
    final uid = AccountScope.userOf(context)?.uid;
    if (repository != _repository || uid != _uid) {
      _repository = repository;
      _uid = uid;
      _orders = uid == null ? null : repository.watchMine(uid);
    }
  }

  @override
  Widget build(BuildContext context) {
    final orders = _orders;
    if (orders == null) return const SizedBox.shrink();
    return StreamBuilder<List<OrderRecord>>(
      stream: orders,
      builder: (context, snap) {
        final now = ClockScope.nowOf(context);
        final shown = [
          for (final order in snap.data ?? const <OrderRecord>[])
            if (order.isCurrent || _recentlyDeclined(order, now)) order,
        ]..sort((a, b) => a.pickupAt.compareTo(b.pickupAt));
        if (shown.isEmpty) return const SizedBox.shrink();
        return Column(
          children: [
            for (final order in shown) _ActiveOrderCard(order: order, now: now),
          ],
        );
      },
    );
  }
}

bool _recentlyDeclined(OrderRecord order, DateTime now) {
  final at = order.updatedAt;
  return order.status == OrderStatus.declined &&
      at != null &&
      now.difference(at) < _declinedShowsFor;
}

class _ActiveOrderCard extends StatelessWidget {
  const _ActiveOrderCard({required this.order, required this.now});

  final OrderRecord order;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
    child: SoftCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => OrderTrackScreen(orderId: order.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
          child: Row(
            children: [
              const IconDisc(Icons.receipt_long_rounded, size: 46),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${order.code} · ${order.storeName}',
                      style: Brand.text(16, weight: 900, color: Brand.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${order.customerChip} · '
                      '${pickupShort(order.pickupAt, now)}',
                      style: Brand.text(14, weight: 700, color: Brand.slate),
                    ),
                    if (order.customerUnread > 0) ...[
                      const SizedBox(height: 4),
                      UnreadLine(order.customerUnread),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Brand.slate),
            ],
          ),
        ),
      ),
    ),
  );
}
