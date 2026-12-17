import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../chat/chat_parts.dart';
import '../common/clock.dart';
import '../device/device_services.dart';
import '../order/order_bar.dart';
import '../order/order_record.dart';
import '../order/order_repository.dart';
import '../order/pickup.dart';
import '../orders/order_parts.dart';
import '../stores/product_data.dart';
import '../theme/brand.dart';
import '../widgets/counter_bell_art.dart';
import '../widgets/micro_motion.dart';
import '../widgets/page_parts.dart';
import '../widgets/placeholders.dart';
import 'side_parts.dart';
import 'store_order_screen.dart';

/// A store's orders, live, by what to do next: New, To prepare, Preparing,
/// Ready, then Done today. Rings when an order arrives, a receipt comes in
/// or a customer writes in an order's chat while it is open.
class OrdersBoard extends StatefulWidget {
  const OrdersBoard({super.key, required this.storeId, this.onNeedsAction});

  final String storeId;

  /// Told how many orders need a look (a receipt waiting, or messages the
  /// store hasn't read), each time that number changes.
  final ValueChanged<int>? onNeedsAction;

  @override
  State<OrdersBoard> createState() => _OrdersBoardState();
}

class _OrdersBoardState extends State<OrdersBoard> {
  OrderRepository? _repository;

  /// When today began in Manila: the board holds what ended since.
  DateTime? _midnight;
  StreamSubscription<List<OrderRecord>>? _subscription;

  /// The orders as last heard; null until they first arrive.
  List<OrderRecord>? _orders;
  Object? _error;

  /// Every order's status, payment and unread messages as last heard, to
  /// tell what's new; null until the first list. Kept across a new day's
  /// subscription, so that one doesn't count as new.
  Map<String, (OrderStatus, PaymentState, int)>? _seen;

  /// The last count given to [OrdersBoard.onNeedsAction].
  int? _needsAction;

  /// Every order id the board has listed so far, and the store they belong
  /// to: for the screen only, to give an order that is new to the board one
  /// short glow. Null until the first list.
  Set<String>? _drawnIds;
  String? _drawnFor;

  final _search = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = OrderScope.of(context);
    final midnight = manilaMidnight(ClockScope.nowOf(context));
    if (repository != _repository) {
      _repository = repository;
      _midnight = midnight;
      _seen = null;
      _listen();
    } else if (midnight != _midnight) {
      _midnight = midnight;
      _listen();
    }
  }

  @override
  void didUpdateWidget(OrdersBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storeId != widget.storeId) {
      _orders = null;
      _seen = null;
      _listen();
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _search.dispose();
    super.dispose();
  }

  void _listen() {
    unawaited(_subscription?.cancel());
    _error = null;
    _subscription = _repository!
        .watchStoreOrders(widget.storeId, _midnight!)
        .listen(_heard, onError: _failed);
  }

  void _retry() => setState(_listen);

  void _heard(List<OrderRecord> orders) {
    final seen = _seen;
    // Not on the first list: only what changed while the board was open.
    final ring =
        seen != null &&
        orders.any((o) {
          final before = seen[o.id];
          if (before == null) return o.status == OrderStatus.sent;
          return (o.payment == PaymentState.checking &&
                  before.$2 != PaymentState.checking) ||
              // A new message from the customer; reading one doesn't ring.
              o.storeUnread > before.$3;
        });
    _seen = {
      ...?seen,
      for (final o in orders) o.id: (o.status, o.payment, o.storeUnread),
    };
    if (ring) unawaited(DeviceScope.of(context).ring());
    setState(() {
      _orders = orders;
      _error = null;
    });
    final needsAction = orders
        .where((o) => _receiptWaiting(o) || o.storeUnread > 0)
        .length;
    if (needsAction != _needsAction) {
      _needsAction = needsAction;
      widget.onNeedsAction?.call(needsAction);
    }
  }

  void _failed(Object error) {
    debugPrint('Store orders failed to load: $error');
    setState(() => _error = error);
  }

  void _open(OrderRecord order) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => StoreOrderScreen(orderId: order.id),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final orders = _orders;
    if (_error != null) {
      return SideProblem(
        message: "Couldn't load the orders. Check your connection.",
        onRetry: _retry,
      );
    }
    if (orders == null) {
      return const SideLoading(
        text: 'Loading orders…',
        placeholder: OrderRowsSkeleton(),
      );
    }
    // The orders listed for the first time glow; none on the first list,
    // which was there before anyone looked.
    if (_drawnFor != widget.storeId) {
      _drawnIds = null;
      _drawnFor = widget.storeId;
    }
    final drawn = _drawnIds;
    final fresh = drawn == null
        ? const <String>{}
        : {
            for (final o in orders)
              if (!drawn.contains(o.id)) o.id,
          };
    _drawnIds = {...?drawn, for (final o in orders) o.id};
    // Once drawn, a new order is no longer new: build again after this
    // frame, so a row the list rebuilds later (scrolled away and back)
    // doesn't glow a second time. The glow already playing carries on.
    if (fresh.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    if (orders.isEmpty) {
      return const SideEmpty(
        text: 'No orders right now. New orders ring while this screen is open.',
        art: CounterBellArt(),
      );
    }
    final now = ClockScope.nowOf(context);
    final midnight = _midnight!;
    final query = _search.text.trim().toUpperCase();
    final shown = [
      for (final o in orders)
        if (o.code.startsWith(query)) o,
    ];
    List<OrderRecord> atStatus(OrderStatus status) => [
      for (final o in shown)
        if (o.status == status) o,
    ]..sort(_bySoonestPickup);
    final sections = [
      ('New', atStatus(OrderStatus.sent)),
      ('To prepare', atStatus(OrderStatus.confirmed)),
      ('Preparing', atStatus(OrderStatus.preparing)),
      ('Ready', atStatus(OrderStatus.ready)),
      (
        'Done today',
        [
          for (final o in shown)
            if (!o.isCurrent)
              if (o.updatedAt case final at? when !at.isBefore(midnight)) o,
        ]..sort(_byLatestChange),
      ),
    ];
    // The faint fork sits behind the list, at the bottom left.
    return Stack(
      children: [
        ForkWatermark.corner,
        ListView(
          padding: const EdgeInsets.only(top: 12, bottom: 32),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _search,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  hintText: 'Find by pickup code',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (sections.every((s) => s.$2.isEmpty))
              const SideNote('No orders with that code.'),
            for (final (title, list) in sections)
              if (list.isNotEmpty) ...[
                SideHeading(title),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: SoftCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < list.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, indent: 16, endIndent: 16),
                          _BoardRow(
                            key: ValueKey(list[i].id),
                            order: list[i],
                            now: now,
                            glow: fresh.contains(list[i].id),
                            onTap: () => _open(list[i]),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
          ],
        ),
      ],
    );
  }
}

/// A receipt the store hasn't checked yet.
bool _receiptWaiting(OrderRecord o) =>
    o.status == OrderStatus.sent && o.payment == PaymentState.checking;

int _bySoonestPickup(OrderRecord a, OrderRecord b) {
  final byTime = a.pickupAt.compareTo(b.pickupAt);
  return byTime != 0 ? byTime : a.id.compareTo(b.id);
}

/// Only for orders with an [OrderRecord.updatedAt].
int _byLatestChange(OrderRecord a, OrderRecord b) {
  final byTime = b.updatedAt!.compareTo(a.updatedAt!);
  return byTime != 0 ? byTime : a.id.compareTo(b.id);
}

/// One order on the board: "P034 · Ana Santos", the pickup time,
/// "2 items · ₱186" and where it is. It glows once ([glow]) when the order
/// is new to the board.
class _BoardRow extends StatelessWidget {
  const _BoardRow({
    super.key,
    required this.order,
    required this.now,
    required this.glow,
    required this.onTap,
  });

  final OrderRecord order;
  final DateTime now;
  final bool glow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final detail = Brand.text(14, weight: 700, color: Brand.slate);
    return ArrivalGlow(
      play: glow,
      child: InkWell(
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
                        '${order.code} · ${order.customerName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Brand.text(16, weight: 900, color: Brand.ink),
                      ),
                      const SizedBox(height: 2),
                      Text(pickupShort(order.pickupAt, now), style: detail),
                      Text(
                        '${itemCount(order.itemCount)} · ${pesos(order.total)}',
                        style: detail,
                      ),
                      // Under the text, not beside it: beside it, the name was
                      // cut off and the pickup time wrapped.
                      const SizedBox(height: 8),
                      StatusChip(order.storeChip),
                      if (order.storeUnread > 0) ...[
                        const SizedBox(height: 6),
                        UnreadLine(order.storeUnread),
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
}
