import 'package:material_ui/material_ui.dart';

import '../order/order_draft.dart' show choiceLabel;
import '../order/order_record.dart';
import '../stores/product_data.dart';
import '../theme/brand.dart';
import '../theme/transitions.dart';
import '../widgets/micro_motion.dart';
import '../widgets/sparkle_burst.dart';

/// An order's status in a small pill, as the lists show it ("Preparing").
class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: const ShapeDecoration(
      shape: StadiumBorder(),
      color: Brand.skyLight,
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Brand.text(13, weight: 800, color: Brand.navy),
    ),
  );
}

/// The five steps of an order, with [current] highlighted: the ones before
/// it are done, the ones after it are still to come.
class OrderSteps extends StatelessWidget {
  const OrderSteps({super.key, required this.current});

  /// The current step: 0 (Sent) to 4 (Picked up); see
  /// [OrderRecord.stepIndex].
  final int current;

  static const labels = [
    'Sent',
    'Payment confirmed',
    'Preparing',
    'Ready for pickup',
    'Picked up',
  ];

  /// Ready for pickup, which sparkles when it comes, and Picked up, where
  /// nothing is left to wait for.
  static const _ready = 3;
  static const _pickedUp = 4;

  // In a layer of its own: the ring, the sparkles and the hops repaint only
  // the steps, not the whole screen.
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < labels.length; i++)
          _Step(
            label: labels[i],
            done: i < current,
            now: i == current,
            ready: i == _ready,
            pulse: i == current && current != _pickedUp,
          ),
      ],
    ),
  );
}

/// One step. Its dot hops when it gets its tick, pulses while the order
/// waits on it ([pulse]) and, on Ready for pickup ([ready]), sparkles when
/// the order gets there.
class _Step extends StatelessWidget {
  const _Step({
    required this.label,
    required this.done,
    required this.now,
    required this.ready,
    required this.pulse,
  });

  final String label;
  final bool done;
  final bool now;
  final bool ready;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    final reached = done || now;
    Widget dot = Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: reached ? Brand.royal : Brand.paperLight,
        border: Border.all(color: reached ? Brand.royal : Brand.mist, width: 2),
      ),
      child: done
          ? const Icon(Icons.check_rounded, size: 14, color: Brand.paperLight)
          : (now
                ? Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Brand.paperLight,
                    ),
                  )
                : null),
    );
    if (pulse) dot = PulseRing(child: dot);
    if (ready) dot = SparkleBurst(active: now, child: dot);
    return Semantics(
      label: '$label, ${now ? 'now' : (done ? 'done' : 'to come')}',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: brandDuration(context, BrandMotion.settle),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: now ? Brand.skyLight : null,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            // Always first in the row, so it lives on to see its tick come.
            BumpOnChange(value: done, child: dot),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: Brand.text(
                  now ? 16 : 15,
                  weight: now ? 900 : 700,
                  color: now ? Brand.navy : (done ? Brand.ink : Brand.slate),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Everything chosen for an item, in one line: Large · 50% sugar · Pearls ·
/// “less ice” (as the order screen showed it before sending).
String itemDetails(OrderItem item) => [
  ?item.size?.name,
  for (final c in item.choices) choiceLabel(c),
  for (final a in item.addons) a.name,
  if (item.note.isNotEmpty) '“${item.note}”',
].join(' · ');

/// An order's items with their totals ("Iced Latte × 1 … ₱98"), what was
/// chosen under each, then the order's total.
class OrderItemsSummary extends StatelessWidget {
  const OrderItemsSummary(this.order, {super.key});

  final OrderRecord order;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final item in order.items) ...[
        _AmountRow('${item.name} × ${item.qty}', pesos(item.lineTotal)),
        if (itemDetails(item) case final details when details.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              details,
              style: Brand.text(13.5, weight: 600, color: Brand.slate),
            ),
          ),
      ],
      const Divider(height: 24),
      _AmountRow('Total', pesos(order.total), bold: true),
    ],
  );
}

class _AmountRow extends StatelessWidget {
  const _AmountRow(this.label, this.amount, {this.bold = false});

  final String label;
  final String amount;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = Brand.text(
      bold ? 18 : 15,
      weight: bold ? 900 : 700,
      color: bold ? Brand.ink : Brand.slate,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(amount, style: style),
        ],
      ),
    );
  }
}
