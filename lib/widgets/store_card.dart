import 'package:material_ui/material_ui.dart';

import '../common/clock.dart';
import '../order/order_bar.dart';
import '../stores/open_status.dart';
import '../stores/store_data.dart';
import '../stores/store_screen.dart';
import '../theme/brand.dart';
import 'micro_motion.dart';
import 'store_tile.dart';

/// "Open · closes 9:00 PM" and the like: royal while the store is open and
/// taking orders, slate otherwise.
class OpenStatusText extends StatelessWidget {
  const OpenStatusText(
    this.status, {
    super.key,
    required this.store,
    this.size = 14,
  });

  final String status;
  final Store store;
  final double size;

  @override
  Widget build(BuildContext context) {
    final open = !store.paused && isOpenNow(store, ClockScope.nowOf(context));
    return Text(
      status,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Brand.text(
        size,
        weight: 800,
        color: open ? Brand.royal : Brand.slate,
      ),
    );
  }
}

/// A pill saying "Open", "Closed" or "Paused" with a dot: green when the
/// store is taking orders, slate when it isn't. White text either way.
class StatusBadge extends StatelessWidget {
  const StatusBadge(this.badge, {super.key});

  final StoreBadge badge;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: badge.open ? Brand.open : Brand.slate,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 3, 10, 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Brand.paperLight,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              badge.label,
              style: Brand.text(12.5, weight: 900, color: Brand.paperLight),
            ),
          ],
        ),
      ),
    );
  }
}

/// The category on one line, with its icon: "🍴 Food". "Food and Beverages"
/// keeps its wording and gets both icons, scaled down if it is too wide.
class _CategoryLine extends StatelessWidget {
  const _CategoryLine(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final icons = <IconData>{
      for (final part in label.split(RegExp(r'\s+and\s+|\s*[&,/]\s*')))
        ?categoryIcon(part),
    };
    // A fixed height (it grows with the text size), so shrinking a long
    // category never moves the lines under it out of step with a neighbour.
    return SizedBox(
      height: MediaQuery.textScalerOf(context).scale(22),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final icon in icons) ...[
              Icon(icon, size: 15, color: Brand.royal),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              maxLines: 1,
              style: Brand.text(14.5, weight: 600, color: Brand.slate),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small icon for the two kinds of store the app knows, null for any other
/// wording.
IconData? categoryIcon(String category) =>
    switch (category.trim().toLowerCase()) {
      'food' => Icons.restaurant_rounded,
      'beverages' || 'beverage' || 'drinks' => Icons.local_cafe_rounded,
      _ => null,
    };

/// The Stores tab's grid of [StoreCard]s: cards up to 220 wide, 14 apart,
/// [StoreCard.gridExtent] tall.
SliverGridDelegate storeGridDelegate(BuildContext context) =>
    SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 220,
      mainAxisSpacing: 14,
      crossAxisSpacing: 14,
      mainAxisExtent: StoreCard.gridExtent(context),
    );

/// One store: its logo or a painted tile, the name and the category.
/// Tapping it opens the store's page.
class StoreCard extends StatelessWidget {
  const StoreCard({super.key, required this.store});

  final Store store;

  /// How tall Home's row of cards is: the logo's room plus four lines of
  /// text (name, category, Open/Closed, hours), which grow with the phone's
  /// text size so nothing is squeezed.
  static double rowHeight(BuildContext context) =>
      140 + MediaQuery.textScalerOf(context).scale(92);

  /// How tall a card is in the Stores grid: the same, with a smaller logo.
  static double gridExtent(BuildContext context) =>
      118 + MediaQuery.textScalerOf(context).scale(92);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final badge = storeBadge(store, ClockScope.nowOf(context));
    // Presses in a little under a finger; the tap itself is the InkWell's.
    return PressScale(
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => StoreScreen(store: store)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(child: StoreTile(store: store)),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: OrderBadge(storeId: store.id),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  store.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium,
                ),
                const SizedBox(height: 2),
                // One line, always: a long category ("Food and Beverages") is
                // shrunk a little to fit rather than wrapped or cut off.
                _CategoryLine(store.label),
                if (badge != null) ...[
                  const SizedBox(height: 5),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: StatusBadge(badge),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    badge.detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Brand.text(
                      13,
                      weight: 800,
                      color: badge.open ? Brand.open : Brand.slate,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
