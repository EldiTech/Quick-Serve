import 'package:material_ui/material_ui.dart';

import '../stores/product_data.dart';
import '../stores/store_data.dart';
import '../stores/store_repository.dart';
import '../stores/store_screen.dart';
import '../theme/brand.dart';
import '../theme/transitions.dart';
import '../widgets/micro_motion.dart';
import 'cart.dart';
import 'order_screen.dart';

/// "1 item" or "3 items".
String itemCount(int n) => n == 1 ? '1 item' : '$n items';

/// Pinned to the bottom of a store page while an order from that store is
/// in progress: "2 items · ₱186 · View order". It slides up as the first
/// item goes in, and the bag hops when the count changes.
class OrderBar extends StatelessWidget {
  const OrderBar({super.key, required this.store});

  final Store store;

  /// How much room the bar takes, for the list above to keep clear of it.
  static const height = 84.0;

  @override
  Widget build(BuildContext context) {
    final cart = CartScope.of(context);
    final draft = cart.draft;
    final shows = draft != null && draft.storeId == store.id;
    return AnimatedSwitcher(
      duration: brandDuration(context, BrandMotion.settle),
      // Rises into place as it fades in (the size of a card, so fading is
      // cheap enough).
      transitionBuilder: (child, animation) => AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          final t = Curves.easeOutCubic.transform(animation.value);
          return Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, BrandMotion.rise * (1 - t)),
              child: child,
            ),
          );
        },
      ),
      // Keyed only on whether it shows: a new count changes the bar in
      // place, never fading a second bar in over the first.
      child: shows
          ? KeyedSubtree(key: const ValueKey(true), child: _bar(context, cart))
          : const SizedBox.shrink(key: ValueKey(false)),
    );
  }

  Widget _bar(BuildContext context, CartController cart) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => OrderScreen(store: store)),
          ),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            textStyle: Brand.text(16, weight: 900),
          ),
          icon: BumpOnChange(
            value: cart.count,
            child: const Icon(Icons.shopping_bag_rounded),
          ),
          label: Text(
            '${itemCount(cart.count)} · ${pesos(cart.total)} · View order',
          ),
        ),
      ),
    );
  }
}

/// A small pill on a store's card: "Your order · 2".
class OrderBadge extends StatelessWidget {
  const OrderBadge({super.key, required this.storeId});

  final String storeId;

  @override
  Widget build(BuildContext context) {
    final cart = CartScope.of(context);
    if (cart.draft?.storeId != storeId || storeId.isEmpty) {
      return const SizedBox.shrink();
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Brand.bun,
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: Brand.navyDark.withValues(alpha: 0.18),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(
          'Your order · ${cart.count}',
          style: Brand.text(12.5, weight: 900, color: Brand.navyDark),
        ),
      ),
    );
  }
}

/// On Home while an order is in progress: "You have an order from …", with
/// a button back to that store.
class CurrentOrderCard extends StatefulWidget {
  const CurrentOrderCard({super.key});

  @override
  State<CurrentOrderCard> createState() => _CurrentOrderCardState();
}

class _CurrentOrderCardState extends State<CurrentOrderCard> {
  StoreRepository? _repository;
  Stream<List<Store>>? _stores;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = StoreScope.of(context);
    if (repository != _repository) {
      _repository = repository;
      _stores = repository.watchStores();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = CartScope.of(context);
    final draft = cart.draft;
    if (draft == null) return const SizedBox.shrink();
    return StreamBuilder<List<Store>>(
      stream: _stores,
      initialData: storesInHand(_repository!),
      builder: (context, snap) {
        final store = snap.data
            ?.where((s) => s.id == draft.storeId)
            .firstOrNull;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(
                    Icons.shopping_bag_rounded,
                    color: Brand.royal,
                    size: 30,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'You have an order from ${draft.storeName}',
                          style: Brand.text(16, weight: 900, color: Brand.ink),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${itemCount(cart.count)} · ${pesos(cart.total)}',
                          style: Brand.text(
                            14,
                            weight: 700,
                            color: Brand.slate,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (store != null) ...[
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => StoreScreen(store: store),
                        ),
                      ),
                      child: const Text('Open'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
