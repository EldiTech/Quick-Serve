import 'package:material_ui/material_ui.dart';

import '../account/account.dart';
import '../common/clock.dart';
import '../order/order_record.dart';
import '../order/order_repository.dart';
import '../order/pickup.dart';
import '../stores/store_data.dart';
import '../stores/store_repository.dart';
import '../theme/brand.dart';
import '../widgets/page_parts.dart';
import '../widgets/store_tile.dart';
import 'owner_repository.dart';
import 'store_side_screen.dart';

/// "3 new orders", "1 new order" or "No new orders".
String newOrdersLabel(int n) => switch (n) {
  0 => 'No new orders',
  1 => '1 new order',
  _ => '$n new orders',
};

/// On Home, signed in: a card for each store the person runs, with how
/// many orders are new (sent) and a way into the store screen. Nothing for
/// a customer who runs no store.
class OwnerStoreCards extends StatefulWidget {
  const OwnerStoreCards({super.key});

  @override
  State<OwnerStoreCards> createState() => _OwnerStoreCardsState();
}

class _OwnerStoreCardsState extends State<OwnerStoreCards> {
  OwnerRepository? _owners;
  String? _uid;
  Stream<List<String>>? _mine;
  StoreRepository? _storeRepository;
  late Stream<List<Store>> _stores;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final owners = OwnerScope.of(context);
    final uid = AccountScope.userOf(context)?.uid;
    if (owners != _owners || uid != _uid) {
      _owners = owners;
      _uid = uid;
      _mine = uid == null ? null : owners.watchMyStores(uid);
    }
    final stores = StoreScope.of(context);
    if (stores != _storeRepository) {
      _storeRepository = stores;
      _stores = stores.watchStores();
    }
  }

  @override
  Widget build(BuildContext context) {
    // The stores outside, so both streams keep one listener each while the
    // list of owned stores comes and goes.
    return StreamBuilder<List<Store>>(
      stream: _stores,
      initialData: storesInHand(_storeRepository!),
      builder: (context, stores) => StreamBuilder<List<String>>(
        stream: _mine,
        builder: (context, owned) {
          final ids = _mine == null ? const <String>[] : owned.data ?? const [];
          if (ids.isEmpty) return const SizedBox.shrink();
          return Column(
            children: [
              for (final id in ids)
                _OwnerStoreCard(
                  key: ValueKey(id),
                  storeId: id,
                  store: stores.data?.where((s) => s.id == id).firstOrNull,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _OwnerStoreCard extends StatefulWidget {
  const _OwnerStoreCard({super.key, required this.storeId, this.store});

  final String storeId;

  /// Null until the stores have loaded; the card then shows the id.
  final Store? store;

  @override
  State<_OwnerStoreCard> createState() => _OwnerStoreCardState();
}

class _OwnerStoreCardState extends State<_OwnerStoreCard> {
  OrderRepository? _repository;
  late Stream<List<OrderRecord>> _orders;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = OrderScope.of(context);
    if (repository != _repository) {
      _repository = repository;
      _orders = repository.watchStoreOrders(
        widget.storeId,
        manilaMidnight(ClockScope.nowOf(context)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      child: SoftCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                // The store's own logo, as on its card in Stores.
                SizedBox(
                  width: 64,
                  height: 64,
                  child: switch (widget.store) {
                    final store? => StoreTile(
                      store: store,
                      radius: 18,
                      badgeSize: 28,
                    ),
                    null => const IconDisc(Icons.storefront_rounded, size: 64),
                  },
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.store?.name ?? widget.storeId,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Brand.text(17, weight: 900, color: Brand.ink),
                      ),
                      const SizedBox(height: 2),
                      StreamBuilder<List<OrderRecord>>(
                        stream: _orders,
                        builder: (context, snap) {
                          final orders = snap.data;
                          final String text;
                          if (snap.hasError) {
                            text = "Couldn't check for new orders";
                          } else if (orders == null) {
                            text = 'Checking for new orders…';
                          } else {
                            text = newOrdersLabel(
                              orders
                                  .where((o) => o.status == OrderStatus.sent)
                                  .length,
                            );
                          }
                          return Text(
                            text,
                            style: Brand.text(
                              14,
                              weight: 700,
                              color: Brand.slate,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => StoreSideScreen(storeId: widget.storeId),
                ),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              icon: const Icon(Icons.storefront_rounded, size: 20),
              label: const Text('Manage store'),
            ),
          ],
        ),
      ),
    );
  }
}
