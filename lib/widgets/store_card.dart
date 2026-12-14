import 'package:material_ui/material_ui.dart';

import '../common/clock.dart';
import '../order/order_bar.dart';
import '../stores/open_status.dart';
import '../stores/store_data.dart';
import '../stores/store_screen.dart';
import '../theme/brand.dart';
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

/// A small icon for the two kinds of store the app knows, null for any other
/// wording.
IconData? categoryIcon(String category) =>
    switch (category.trim().toLowerCase()) {
      'food' => Icons.restaurant_rounded,
      'beverages' || 'beverage' || 'drinks' => Icons.local_cafe_rounded,
      _ => null,
    };

/// One store: its logo or a painted tile, the name and the category.
/// Tapping it opens the store's page.
class StoreCard extends StatelessWidget {
  const StoreCard({super.key, required this.store});

  final Store store;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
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
              // A long category ("Food and Beverages") wraps to a second line
              // rather than being cut off.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (categoryIcon(store.label) case final icon?) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Icon(icon, size: 15, color: Brand.royal),
                    ),
                    const SizedBox(width: 5),
                  ],
                  Expanded(
                    child: Text(
                      store.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(color: Brand.slate),
                    ),
                  ),
                ],
              ),
              if (openStatus(store, ClockScope.nowOf(context))
                  case final status?)
                OpenStatusText(status, store: store, size: 13),
            ],
          ),
        ),
      ),
    );
  }
}
