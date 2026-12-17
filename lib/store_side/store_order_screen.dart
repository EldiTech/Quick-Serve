import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../chat/chat_parts.dart';
import '../common/clock.dart';
import '../device/device_services.dart';
import '../order/chat_message.dart';
import '../order/order_record.dart';
import '../order/order_repository.dart';
import '../order/pickup.dart';
import '../orders/order_parts.dart';
import '../stores/product_data.dart';
import '../theme/brand.dart';
import '../widgets/page_parts.dart';
import '../widgets/plate_loader.dart';
import 'reason_sheet.dart';
import 'side_parts.dart';

/// The quick reasons offered when declining an order.
const declineReasons = [
  'Sold out',
  'Too busy',
  'Store closed',
  'Not picked up',
];

/// One order, live, for the store: who it's for and when, what to make, the
/// payment to check, and the next step.
class StoreOrderScreen extends StatefulWidget {
  const StoreOrderScreen({super.key, required this.orderId});

  final String orderId;

  @override
  State<StoreOrderScreen> createState() => _StoreOrderScreenState();
}

class _StoreOrderScreenState extends State<StoreOrderScreen> {
  OrderRepository? _orders;
  late Stream<OrderRecord?> _order;

  /// While a change is on its way, so a second tap can't send it twice.
  var _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final orders = OrderScope.of(context);
    if (orders != _orders) {
      _orders = orders;
      _order = orders.watchOrder(widget.orderId);
    }
  }

  void _retry() => setState(() => _order = _orders!.watchOrder(widget.orderId));

  Widget get _problem => SideProblem(
    message: "Couldn't load this order. Check your connection.",
    onRetry: _retry,
  );

  /// Moves [order], as this screen showed it, by [change]. A failure says
  /// why; the screen keeps showing the order as it really is.
  Future<void> _change(OrderRecord order, Map<String, Object?> change) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await _orders!.change(order, change);
    } on OrderException catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _paymentNotFound(OrderRecord order) async {
    final note = await askReason(
      context,
      title: "Why couldn't you find the payment?",
    );
    if (note == null || !mounted) return;
    await _change(order, order.rejectPaymentChange(note));
  }

  Future<void> _decline(OrderRecord order) async {
    final reason = await askReason(
      context,
      title: 'Why are you declining?',
      quickPicks: declineReasons,
    );
    if (reason == null || !mounted) return;
    await _change(order, order.declineChange(reason));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Order ${pickupCode(widget.orderId)}')),
      body: StreamBuilder<OrderRecord?>(
        stream: _order,
        builder: (context, snap) {
          final order = snap.data;
          if (snap.hasError) {
            debugPrint('Order ${widget.orderId} failed to load: ${snap.error}');
            return _problem;
          }
          if (order == null) {
            return snap.connectionState == ConnectionState.waiting
                ? const WaitingState(text: 'Loading the order…')
                : _problem;
          }
          return _OrderDetails(
            order: order,
            now: ClockScope.nowOf(context),
            next: _NextStep(
              order: order,
              busy: _busy,
              onChange: (change) => _change(order, change),
              onPaymentNotFound: () => _paymentNotFound(order),
              onDecline: () => _decline(order),
            ),
          );
        },
      ),
    );
  }
}

class _OrderDetails extends StatelessWidget {
  const _OrderDetails({
    required this.order,
    required this.now,
    required this.next,
  });

  final OrderRecord order;
  final DateTime now;
  final Widget next;

  @override
  Widget build(BuildContext context) {
    final ended =
        order.status == OrderStatus.declined ||
        order.status == OrderStatus.cancelled;
    final paid =
        order.payment == PaymentState.checking ||
        order.payment == PaymentState.received;
    // One column, all built at once: the screen is short, and the parts
    // below the fold (the payment, the buttons) are there for screen
    // readers too.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: StatusChip(order.storeChip),
          ),
          if (order.status == OrderStatus.declined)
            if (order.reason case final reason?)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Reason: “$reason”',
                  style: Brand.text(16, weight: 800, color: Brand.ink),
                ),
              ),
          if (ended && paid)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'If the payment arrived, send ${pesos(order.total)} back '
                'by GCash.',
                style: Brand.text(15, weight: 700, color: Brand.slate),
              ),
            ),
          const SizedBox(height: 14),
          _Customer(order),
          if (order.hasChat) ...[
            const SizedBox(height: 12),
            ChatButton(order: order, side: ChatSide.store),
          ],
          const SizedBox(height: 16),
          Text(
            'Pickup: ${pickupLabel(asap: order.asap, at: order.pickupAt, now: now)}',
            style: Brand.text(16, weight: 800, color: Brand.ink),
          ),
          const SizedBox(height: 14),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: OrderItemsSummary(order),
          ),
          // Once a receipt was sent, it stays here to look back at.
          if (order.payment != PaymentState.due) ...[
            const SizedBox(height: 16),
            _PaymentBox(order),
          ],
          const SizedBox(height: 20),
          next,
        ],
      ),
    );
  }
}

/// Who the order is for, with Call.
class _Customer extends StatelessWidget {
  const _Customer(this.order);

  final OrderRecord order;

  @override
  Widget build(BuildContext context) {
    final phone = order.customerPhone;
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          const IconDisc(Icons.person_outline_rounded, size: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  order.customerName.isEmpty ? 'Customer' : order.customerName,
                  style: Brand.text(17, weight: 900, color: Brand.navy),
                ),
                if (phone.isNotEmpty)
                  Text(
                    formatPhone(phone),
                    style: Brand.text(15, weight: 600, color: Brand.slate),
                  ),
              ],
            ),
          ),
          if (phone.isNotEmpty)
            TextButton.icon(
              onPressed: () => DeviceScope.of(context).call(phone),
              icon: const Icon(Icons.call_outlined, size: 20),
              label: const Text('Call'),
            ),
        ],
      ),
    );
  }
}

/// The amount to look for in GCash, the customer's receipt and their
/// reference number.
class _PaymentBox extends StatelessWidget {
  const _PaymentBox(this.order);

  final OrderRecord order;

  @override
  Widget build(BuildContext context) {
    final ref = order.paymentRef ?? '';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Brand.skyLight,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Amount to check in GCash: ${pesos(order.total)}',
              style: Brand.text(17, weight: 900, color: Brand.navy),
            ),
            const SizedBox(height: 12),
            _Receipt(order),
            const SizedBox(height: 12),
            Text(
              ref.isEmpty ? 'No reference number' : 'Reference: $ref',
              style: Brand.text(16, weight: 800, color: Brand.ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// The receipt, asked for again whenever the payment changes (a receipt
/// sent again after "Payment not found" replaces the first). Tap to see it
/// large.
class _Receipt extends StatefulWidget {
  const _Receipt(this.order);

  final OrderRecord order;

  @override
  State<_Receipt> createState() => _ReceiptState();
}

class _ReceiptState extends State<_Receipt> {
  String? _key;
  Future<Uint8List?>? _receipt;

  Future<Uint8List?> _receiptOf(OrderRecord order, {bool again = false}) {
    final key = receiptKey(order);
    if (again || key != _key) {
      _key = key;
      _receipt = OrderScope.of(context).receipt(order.id);
    }
    return _receipt!;
  }

  void _enlarge(Uint8List bytes) => showDialog<void>(
    context: context,
    builder: (dialog) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: InteractiveViewer(
              maxScale: 5,
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                semanticLabel: 'GCash receipt',
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final style = Brand.text(15, weight: 700, color: Brand.slate);
    return FutureBuilder<Uint8List?>(
      future: _receiptOf(widget.order),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return Text('Loading the receipt…', style: style);
        }
        final bytes = snap.data;
        if (bytes == null) {
          return Row(
            children: [
              Expanded(child: Text("Couldn't load the receipt.", style: style)),
              TextButton(
                onPressed: () => setState(() {
                  _receiptOf(widget.order, again: true);
                }),
                child: const Text('Try again'),
              ),
            ],
          );
        }
        return Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            button: true,
            label: 'GCash receipt. Tap to see it large.',
            excludeSemantics: true,
            child: InkWell(
              onTap: () => _enlarge(bytes),
              borderRadius: BorderRadius.circular(12),
              // A fixed box: the page doesn't jump when the picture is ready,
              // and a tall screenshot shows whole.
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(
                  color: Brand.paperLight,
                  child: Image.memory(
                    bytes,
                    width: 160,
                    height: 220,
                    fit: BoxFit.contain,
                    cacheHeight: 660,
                    gaplessPlayback: true,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// What the store can do next, by where the order is. A finished order
/// has nothing.
class _NextStep extends StatelessWidget {
  const _NextStep({
    required this.order,
    required this.busy,
    required this.onChange,
    required this.onPaymentNotFound,
    required this.onDecline,
  });

  final OrderRecord order;

  /// While a change is on its way: every button waits.
  final bool busy;
  final ValueChanged<Map<String, Object?>> onChange;
  final VoidCallback onPaymentNotFound;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    if (!order.isCurrent) return const SizedBox.shrink();
    final checking =
        order.status == OrderStatus.sent &&
        order.payment == PaymentState.checking;
    final waiting = switch ((order.status, order.payment)) {
      (OrderStatus.sent, PaymentState.rejected) =>
        'Waiting for the customer to send the receipt again.',
      (OrderStatus.sent, PaymentState.checking) => null,
      (OrderStatus.sent, _) => "Waiting for the customer's payment.",
      _ => null,
    };
    final forward = switch (order.status) {
      OrderStatus.sent when checking => (
        'Payment received',
        order.confirmPaymentChange(),
      ),
      OrderStatus.confirmed => (
        'Start preparing',
        order.startPreparingChange(),
      ),
      OrderStatus.preparing => ('Ready for pickup', order.readyChange()),
      OrderStatus.ready => ('Picked up', order.pickedUpChange()),
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (waiting != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              waiting,
              textAlign: TextAlign.center,
              style: Brand.text(16, weight: 700, color: Brand.slate),
            ),
          ),
        if (forward case (final label, final change)?)
          FilledButton(
            onPressed: busy ? null : () => onChange(change),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              textStyle: Brand.text(16, weight: 900),
            ),
            child: Text(label),
          ),
        if (checking) ...[
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: busy ? null : onPaymentNotFound,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: Brand.paperLight,
            ),
            child: const Text('Payment not found'),
          ),
        ],
        const SizedBox(height: 10),
        TextButton(
          onPressed: busy ? null : onDecline,
          style: TextButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          child: const Text('Decline order'),
        ),
      ],
    );
  }
}
