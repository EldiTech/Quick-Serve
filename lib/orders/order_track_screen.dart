import 'package:material_ui/material_ui.dart';

import '../chat/chat_parts.dart';
import '../common/clock.dart';
import '../device/device_services.dart';
import '../notify/on_screen_mark.dart';
import '../order/chat_message.dart';
import '../order/order_record.dart';
import '../order/order_repository.dart';
import '../order/pickup.dart';
import '../stores/store_data.dart';
import '../stores/store_repository.dart';
import '../theme/brand.dart';
import '../theme/transitions.dart';
import '../widgets/page_parts.dart';
import '../widgets/plate_loader.dart';
import 'order_again.dart';
import 'order_parts.dart';
import 'pay_card.dart';

/// One order, live: where it is, the pickup code, paying, the steps, the
/// store and what was ordered. Opened after Place order, from Home and from
/// the Orders tab.
class OrderTrackScreen extends StatefulWidget {
  const OrderTrackScreen({
    super.key,
    required this.orderId,
    this.fromCheckout = false,
    this.note,
    this.now,
  });

  final String orderId;

  /// Opened right after Place order: offers Done, which goes back the way
  /// the old confirmation screen did.
  final bool fromCheckout;

  /// Said at the top, when there's something to explain.
  final String? note;

  /// When set, used instead of [ClockScope] (checkout's clock).
  final DateTime Function()? now;

  @override
  State<OrderTrackScreen> createState() => _OrderTrackScreenState();
}

class _OrderTrackScreenState extends State<OrderTrackScreen> {
  OrderRepository? _orders;
  late Stream<OrderRecord?> _order;
  StoreRepository? _storeRepository;
  late Stream<List<Store>> _stores;

  /// While a cancel is on its way.
  var _cancelling = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final orders = OrderScope.of(context);
    if (orders != _orders) {
      _orders = orders;
      _order = orders.watchOrder(widget.orderId);
    }
    final stores = StoreScope.of(context);
    if (stores != _storeRepository) {
      _storeRepository = stores;
      _stores = stores.watchStores();
    }
  }

  void _retry() => setState(() => _order = _orders!.watchOrder(widget.orderId));

  Future<void> _cancel(OrderRecord order) async {
    final orders = OrderScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Cancel this order?'),
        content: order.payment == PaymentState.checking
            ? Text(
                "You've sent a payment. ${order.storeName} will need to send "
                'it back; call them.',
              )
            : null,
        actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
        actions: [
          StackedDialogActions(
            // The safe choice is the strong one; cancelling is quieter and red.
            keep: FilledButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Keep order'),
            ),
            confirm: TextButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(dialog).colorScheme.error,
              ),
              child: const Text('Cancel order'),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _cancelling = true);
    try {
      await orders.change(order, order.cancelChange());
    } on OrderException catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OnScreenMark.order(
      orderId: widget.orderId,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Your order'),
          automaticallyImplyLeading: !widget.fromCheckout,
        ),
        // The stores outside the order, so both keep listening while the
        // order comes and goes (an error, then Try again).
        body: StreamBuilder<List<Store>>(
          stream: _stores,
          initialData: storesInHand(_storeRepository!),
          builder: (context, stores) => StreamBuilder<OrderRecord?>(
            stream: _order,
            builder: (context, snap) {
              final order = snap.data;
              if (snap.hasError) {
                debugPrint(
                  'Order ${widget.orderId} failed to load: ${snap.error}',
                );
                return _Problem(onRetry: _retry);
              }
              if (order == null) {
                return snap.connectionState == ConnectionState.waiting
                    ? const _Waiting()
                    : _Problem(onRetry: _retry);
              }
              return _OrderView(
                order: order,
                store: stores.data
                    ?.where((s) => s.id == order.storeId)
                    .firstOrNull,
                note: widget.note,
                now: widget.now?.call() ?? ClockScope.nowOf(context),
                cancelling: _cancelling,
                onCancel: () => _cancel(order),
              );
            },
          ),
        ),
        bottomNavigationBar: widget.fromCheckout
            ? DecoratedBox(
                // A line above, so the page doesn't just stop behind the button.
                decoration: const BoxDecoration(
                  color: Brand.paperLight,
                  border: Border(top: BorderSide(color: Brand.mist)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        textStyle: Brand.text(16, weight: 900),
                      ),
                      child: const Text('Done'),
                    ),
                  ),
                ),
              )
            : null,
      ),
    );
  }
}

class _OrderView extends StatelessWidget {
  const _OrderView({
    required this.order,
    required this.store,
    required this.note,
    required this.now,
    required this.cancelling,
    required this.onCancel,
  });

  final OrderRecord order;
  final Store? store;
  final String? note;
  final DateTime now;
  final bool cancelling;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final ended =
        order.status == OrderStatus.declined ||
        order.status == OrderStatus.cancelled;
    final paying =
        order.canPay ||
        (order.status == OrderStatus.sent &&
            order.payment == PaymentState.checking);
    // One column, all built at once: the screen is short, and the parts
    // below the fold (items, total) are there for screen readers too.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (note case final note?) ...[
            _Note(note),
            const SizedBox(height: 16),
          ],
          // A new status's words fade in over the old ones.
          AnimatedSwitcher(
            duration: brandDuration(context, BrandMotion.settle),
            child: Text(
              order.headline,
              key: ValueKey(order.headline),
              textAlign: TextAlign.center,
              style: Brand.text(
                24,
                weight: 900,
                color: Brand.navy,
                height: 1.2,
              ),
            ),
          ),
          if (!ended) ...[const SizedBox(height: 16), _Code(order.code)],
          if (paying) ...[
            const SizedBox(height: 20),
            PayCard(order: order, store: store),
          ],
          if (order.stepIndex >= 0) ...[
            const SizedBox(height: 20),
            OrderSteps(current: order.stepIndex),
          ],
          if (order.status == OrderStatus.declined) ...[
            if (order.reason case final reason?) ...[
              const SizedBox(height: 16),
              Text(
                '“$reason”',
                textAlign: TextAlign.center,
                style: Brand.text(17, weight: 800, color: Brand.ink),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              'If you paid, ${order.storeName} will send it back by GCash. '
              "Call them if it doesn't arrive.",
              textAlign: TextAlign.center,
              style: Brand.text(
                15,
                weight: 600,
                color: Brand.slate,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 20),
          Text(
            'Pickup: ${pickupLabel(asap: order.asap, at: order.pickupAt, now: now)}',
            style: Brand.text(16, weight: 800, color: Brand.ink),
          ),
          const SizedBox(height: 14),
          _StoreBlock(order: order, store: store),
          const SizedBox(height: 20),
          OrderItemsSummary(order),
          if (order.canCancel) ...[
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: cancelling ? null : onCancel,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                foregroundColor: Theme.of(context).colorScheme.error,
                backgroundColor: Brand.paperLight,
              ),
              child: const Text('Cancel order'),
            ),
          ],
          // A finished order, from a store that's still in the app.
          if (store case final shop? when !order.isCurrent) ...[
            const SizedBox(height: 24),
            _OrderAgainButton(order: order, store: shop),
          ],
        ],
      ),
    );
  }
}

class _OrderAgainButton extends StatefulWidget {
  const _OrderAgainButton({required this.order, required this.store});

  final OrderRecord order;
  final Store store;

  @override
  State<_OrderAgainButton> createState() => _OrderAgainButtonState();
}

class _OrderAgainButtonState extends State<_OrderAgainButton> {
  /// While the menu loads, so a second tap can't add everything twice.
  var _busy = false;

  Future<void> _orderAgain() async {
    setState(() => _busy = true);
    try {
      await orderAgain(context, widget.order, widget.store);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: _busy ? null : _orderAgain,
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(52),
      textStyle: Brand.text(16, weight: 900),
    ),
    icon: const Icon(Icons.replay_rounded, size: 20),
    label: const Text('Order again'),
  );
}

/// The pickup code, large, to show at the counter.
class _Code extends StatelessWidget {
  const _Code(this.code);

  final String code;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      padding: const EdgeInsets.fromLTRB(28, 12, 28, 12),
      decoration: BoxDecoration(
        color: Brand.skyLight,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Text(
            code,
            style: Brand.text(
              44,
              weight: 900,
              color: Brand.navy,
              letterSpacing: 4,
            ),
          ),
          Text(
            'Show this at the counter',
            style: Brand.text(14, weight: 700, color: Brand.slate),
          ),
        ],
      ),
    ),
  );
}

/// The store: its name, where it is with Get directions, and Call store.
class _StoreBlock extends StatelessWidget {
  const _StoreBlock({required this.order, required this.store});

  final OrderRecord order;
  final Store? store;

  @override
  Widget build(BuildContext context) {
    final store = this.store;
    final address = store?.address ?? '';
    final phone = store?.phone ?? '';
    final device = DeviceScope.of(context);
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            store?.name ?? order.storeName,
            style: Brand.text(17, weight: 900, color: Brand.navy),
          ),
          if (address.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                address,
                style: Brand.text(15, weight: 600, color: Brand.slate),
              ),
            ),
          Wrap(
            spacing: 4,
            children: [
              if (address.isNotEmpty)
                TextButton.icon(
                  onPressed: () =>
                      device.openMaps(geo: store?.geo, address: address),
                  icon: const Icon(Icons.directions_outlined, size: 20),
                  label: const Text('Get directions'),
                ),
              if (phone.isNotEmpty)
                TextButton.icon(
                  onPressed: () => device.call(phone),
                  icon: const Icon(Icons.call_outlined, size: 20),
                  label: const Text('Call store'),
                ),
            ],
          ),
          // Under the store's other ways to reach it, once the payment is
          // confirmed; after pickup, only if there were messages.
          if (order.hasChat)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 4, 8),
              child: ChatButton(order: order, side: ChatSide.customer),
            ),
        ],
      ),
    );
  }
}

/// Something to explain, above everything else.
class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Brand.skyLight,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, color: Brand.navy),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Brand.text(15, weight: 700, color: Brand.navy),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Before the order first arrives: the brand's plate over today's words
/// (the plate only if the wait passes a moment).
class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) =>
      const WaitingState(text: 'Loading your order…');
}

class _Problem extends StatelessWidget {
  const _Problem({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "Couldn't load this order. Check your connection.",
            textAlign: TextAlign.center,
            style: Brand.text(16, weight: 700, color: Brand.slate),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}
