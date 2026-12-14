import 'package:material_ui/material_ui.dart';

import '../stores/product_data.dart';
import '../stores/store_data.dart';
import '../stores/store_repository.dart';
import '../theme/brand.dart';
import '../widgets/paper_backdrop.dart';
import 'cart.dart';
import 'checkout_screen.dart';
import 'live_store.dart';
import 'order_draft.dart';
import 'product_sheet.dart';

/// What a line that can't be ordered says.
String? lineProblem(LineState state) => switch (state) {
  LineState.ok => null,
  LineState.soldOut => 'Sold out',
  LineState.gone => 'No longer on the menu',
  LineState.optionsChanged => 'Options changed, tap to edit',
};

/// The order in progress at [store]: each item with its choices, to change
/// or remove, then Checkout. Prices are checked against the live menu.
class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, required this.store});

  final Store store;

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> with LiveStore<OrderScreen> {
  @override
  Store get openedStore => widget.store;

  StoreRepository? _repository;
  late Stream<List<Product>> _menu;
  var _leaving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = StoreScope.of(context);
    if (repository != _repository) {
      _repository = repository;
      _menu = repository.watchMenu(widget.store.id);
    }
    followStore(repository);
  }

  /// Back to the store once there's nothing left to show.
  void _leave() {
    if (_leaving) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route == null) return;
      // Under another page (the order was just sent), go quietly: popping
      // would close the page on top instead.
      if (route.isCurrent) {
        Navigator.of(context).pop();
      } else {
        Navigator.of(context).removeRoute(route);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cart = CartScope.of(context);
    final draft = cart.draft;
    if (draft == null || draft.storeId != widget.store.id) {
      _leave();
      return const Scaffold(body: PaperBackdrop());
    }
    return StreamBuilder<List<Product>>(
      stream: _menu,
      builder: (context, snap) {
        final menu = snap.data;
        // Until the menu arrives, the lines show at their saved prices.
        final lines = menu == null
            ? [
                for (final l in draft.lines)
                  PricedLine(l, LineState.ok, l.unitPrice),
              ]
            : reprice(draft, menu, liveStore);
        final total = pricedTotal(lines);
        final ready = menu != null && canCheckOut(lines);
        final removable = lines
            .where(
              (l) => l.state == LineState.soldOut || l.state == LineState.gone,
            )
            .map((l) => l.line.id)
            .toList();
        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Your order'),
                Text(
                  liveStore.name,
                  style: Brand.text(14, weight: 700, color: Brand.slate),
                ),
              ],
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              for (final l in lines)
                _LineCard(
                  priced: l,
                  onEdit: () => _edit(l, menu),
                  onQty: (q) => cart.setQty(l.line.id, q),
                  onRemove: () => cart.remove(l.line.id),
                ),
              if (removable.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      for (final id in removable) {
                        cart.remove(id);
                      }
                    },
                    icon: const Icon(Icons.delete_sweep_rounded),
                    label: const Text('Remove sold-out items'),
                  ),
                ),
              if (lines.any((l) => l.priceChanged))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Prices updated',
                    style: Brand.text(14, weight: 800, color: Brand.royal),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Total',
                        style: Brand.text(18, weight: 900, color: Brand.ink),
                      ),
                    ),
                    Text(
                      pesos(total),
                      style: Brand.text(18, weight: 900, color: Brand.navy),
                    ),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                onPressed: ready
                    ? () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CheckoutScreen(store: liveStore),
                        ),
                      )
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                  textStyle: Brand.text(16, weight: 900),
                ),
                child: Text('Checkout · ${pesos(total)}'),
              ),
            ),
          ),
        );
      },
    );
  }

  void _edit(PricedLine priced, List<Product>? menu) {
    final product = menu
        ?.where((p) => p.id == priced.line.productId)
        .firstOrNull;
    if (menu == null) return;
    if (product == null || !product.available) {
      // Nothing to edit: say why, and what to do.
      final name = priced.line.name;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              product == null
                  ? '$name is no longer on the menu. Remove it to check out.'
                  : '$name is sold out right now. Remove it to check out.',
            ),
          ),
        );
      return;
    }
    showProductSheet(
      context,
      store: liveStore,
      product: product,
      menuSections: {for (final p in menu) p.section},
      editing: priced.line,
    );
  }
}

class _LineCard extends StatelessWidget {
  const _LineCard({
    required this.priced,
    required this.onEdit,
    required this.onQty,
    required this.onRemove,
  });

  final PricedLine priced;
  final VoidCallback onEdit;
  final ValueChanged<int> onQty;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final line = priced.line;
    final problem = lineProblem(priced.state);
    final card = Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      line.name,
                      style: Brand.text(16, weight: 900, color: Brand.ink),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 10, top: 2),
                    child: Text(
                      pesos(priced.lineTotal),
                      style: Brand.text(16, weight: 900, color: Brand.navy),
                    ),
                  ),
                ],
              ),
              if (line.summary.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 10),
                  child: Text(
                    line.summary,
                    style: Brand.text(14, weight: 600, color: Brand.slate),
                  ),
                ),
              if (problem != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    problem,
                    style: Brand.text(
                      13,
                      weight: 800,
                      color: const Color(0xFFA32121),
                    ),
                  ),
                ),
              Row(
                children: [
                  QtyStepper(qty: line.qty, onChanged: onQty, allowZero: true),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Remove',
                    onPressed: onRemove,
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Dismissible(
        key: ValueKey(line.id),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => onRemove(),
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 24),
          decoration: BoxDecoration(
            color: const Color(0xFFFDEAEA),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(
            Icons.delete_outline_rounded,
            color: Color(0xFFA32121),
          ),
        ),
        child: priced.state == LineState.ok
            ? card
            : Opacity(opacity: 0.62, child: card),
      ),
    );
  }
}
