import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../stores/product_data.dart';
import '../stores/store_repository.dart';
import '../theme/brand.dart';
import '../widgets/page_controls.dart';
import '../widgets/page_parts.dart';
import '../widgets/placeholders.dart';
import '../widgets/storefront_art.dart';
import 'owner_repository.dart';
import 'side_parts.dart';

/// The store's menu, live, by section, each item with an Available switch:
/// off is sold out. A flip shows at once and flips back if it isn't saved.
/// A long menu comes in pages of [ownerMenuPageSize].
class MenuSwitches extends StatefulWidget {
  const MenuSwitches({super.key, required this.storeId});

  final String storeId;

  @override
  State<MenuSwitches> createState() => _MenuSwitchesState();
}

/// How many items one page of the owner's menu holds.
const ownerMenuPageSize = 20;

class _MenuSwitchesState extends State<MenuSwitches> {
  final _scroll = ScrollController();
  var _page = 1;

  StoreRepository? _repository;
  StreamSubscription<List<Product>>? _subscription;

  /// The menu as last heard; null until it first arrives.
  List<Product>? _menu;
  Object? _error;

  /// Switches flipped here that the menu doesn't show yet, by product id.
  final _flipped = <String, bool>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = StoreScope.of(context);
    if (repository != _repository) {
      _repository = repository;
      _listen();
    }
  }

  @override
  void didUpdateWidget(MenuSwitches oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storeId != widget.storeId) {
      _menu = null;
      _flipped.clear();
      _page = 1;
      _listen();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  void _listen() {
    unawaited(_subscription?.cancel());
    _error = null;
    _subscription = _repository!
        .watchMenu(widget.storeId)
        .listen(_heard, onError: _failed);
  }

  void _heard(List<Product> menu) => setState(() {
    _menu = menu;
    _error = null;
    // A flip the menu now shows is done.
    _flipped.removeWhere(
      (id, on) => menu.any((p) => p.id == id && p.available == on),
    );
  });

  void _failed(Object error) {
    debugPrint('Menu failed to load: $error');
    setState(() => _error = error);
  }

  Future<void> _flip(Product product, bool on) async {
    final owners = OwnerScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _flipped[product.id] = on);
    try {
      await owners.setAvailable(widget.storeId, product.id, on);
    } on OwnerException catch (e) {
      if (!mounted) return;
      // Back as the menu has it, unless it was flipped again meanwhile.
      if (_flipped[product.id] == on) {
        setState(() => _flipped.remove(product.id));
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return SideProblem(
        message: "Couldn't load the menu. Check your connection.",
        onRetry: () => setState(_listen),
      );
    }
    final menu = _menu;
    if (menu == null) {
      return const SideLoading(
        text: 'Loading the menu…',
        placeholder: SwitchRowsSkeleton(),
      );
    }
    if (menu.isEmpty) {
      return const SideEmpty(
        text: 'No items on the menu yet.',
        art: SimpleStorefrontArt(),
      );
    }
    final pages = pageCount(menu.length, ownerMenuPageSize);
    final page = _page.clamp(1, pages);
    // This page's items, by section, in the order their first item comes
    // (the menu arrives in menu order). A section split across pages has
    // its heading on each.
    final sections = <String, List<Product>>{};
    for (final p in pageOf(menu, page, ownerMenuPageSize)) {
      sections
          .putIfAbsent(p.section.isEmpty ? 'Other' : p.section, () => [])
          .add(p);
    }
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        for (final MapEntry(key: section, value: products)
            in sections.entries) ...[
          SideHeading(section),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SoftCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < products.length; i++) ...[
                    if (i > 0)
                      const Divider(height: 1, indent: 16, endIndent: 16),
                    SwitchListTile(
                      title: Text(
                        products[i].name,
                        style: Brand.text(16.5, weight: 700, color: Brand.ink),
                      ),
                      subtitle: const Text('Available'),
                      value: _flipped[products[i].id] ?? products[i].available,
                      onChanged: (on) => _flip(products[i], on),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        if (pages > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: PageControls(
              page: page,
              pages: pages,
              total: menu.length,
              pageSize: ownerMenuPageSize,
              label: 'Menu pages',
              onGo: _goTo,
            ),
          ),
      ],
    );
  }

  void _goTo(int page) {
    setState(() => _page = page);
    if (_scroll.hasClients) {
      unawaited(
        _scroll.animateTo(
          0,
          duration: MediaQuery.disableAnimationsOf(context)
              ? const Duration(milliseconds: 1)
              : const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }
}
