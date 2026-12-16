import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../common/clock.dart';
import '../device/device_services.dart';
import '../order/live_store.dart';
import '../order/order_bar.dart';
import '../order/product_sheet.dart';
import '../theme/brand.dart';
import '../widgets/menu_description.dart';
import '../widgets/micro_motion.dart';
import '../widgets/page_controls.dart';
import '../widgets/paper_backdrop.dart';
import '../widgets/placeholders.dart';
import '../widgets/store_card.dart' show OpenStatusText, categoryIcon;
import '../widgets/store_tile.dart';
import '../widgets/storefront_art.dart';
import 'open_status.dart';
import 'product_data.dart';
import 'product_picture.dart';
import 'search.dart';
import 'store_data.dart';
import 'store_repository.dart';

export '../widgets/page_controls.dart' show pageWindow;

/// A store's page: who it is, then its menu (sections of products with
/// pictures and prices) and the add-ons it offers.
class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key, required this.store});

  final Store store;

  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

/// How many products one page of the menu holds.
const menuPageSize = 10;

/// The main filter's keys. A store with categories has one key per category
/// (its name, "Food", "Beverages"…); any other store has [_menuTab] for its
/// whole menu. [_addonsTab] is the add-ons list.
const _menuTab = '';
const _addonsTab = '\u0000add-ons';

class _StoreScreenState extends State<StoreScreen> with LiveStore<StoreScreen> {
  @override
  Store get openedStore => widget.store;

  StoreRepository? _repository;
  late Stream<List<Product>> _menu;
  final _scroll = ScrollController();
  final _search = TextEditingController();
  var _page = 1;
  late var _tab = widget.store.categories.length > 1
      ? widget.store.categories.first
      : _menuTab;

  // What the person narrowed the list to.
  var _query = '';
  String? _section; // products: one section, or null for all
  var _availableOnly = false;
  String? _group; // add-ons: one group, or null for all

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _showTab(String tab) {
    if (tab == _tab) return;
    _search.clear();
    setState(() {
      _tab = tab;
      _query = '';
      _section = null;
      _availableOnly = false;
      _group = null;
      _page = 1;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Any change to the filters starts again from the first page.
  void _narrow(VoidCallback change) => setState(() {
    change();
    _page = 1;
  });

  void _clearFilters() {
    _search.clear();
    _narrow(() {
      _query = '';
      _section = null;
      _availableOnly = false;
      _group = null;
    });
  }

  void _goTo(int page) {
    setState(() => _page = page);
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = StoreScope.of(context);
    if (repository != _repository) {
      _repository = repository;
      _menu = repository.watchMenu(widget.store.id);
    }
    // Pausing, hours, terms and add-ons can change while the page is open.
    followStore(repository);
  }

  void _reload() =>
      setState(() => _menu = _repository!.watchMenu(widget.store.id));

  @override
  Widget build(BuildContext context) {
    final store = liveStore;
    final byCategory = store.categories.length > 1;
    // The main filter: Food | Beverages | Add-ons, or Products | Add-ons.
    final tabs = [
      if (byCategory)
        for (final c in store.categories) (c, c)
      else
        (_menuTab, 'Products'),
      if (store.addons.isNotEmpty)
        (_addonsTab, 'Add-ons (${store.addons.length})'),
    ];
    // The tab chosen, or the first one if the store has since dropped it.
    final tab = tabs.any((t) => t.$1 == _tab) ? _tab : tabs.first.$1;
    // The menu as the chosen category sees it (the store itself otherwise).
    final view = byCategory && store.categories.contains(tab)
        ? store.forCategory(tab)
        : store;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(backgroundColor: Colors.transparent),
      // The order in progress here; the menu above stops short of it.
      bottomNavigationBar: OrderBar(store: store),
      body: Stack(
        children: [
          const Positioned.fill(child: PaperBackdrop()),
          SafeArea(
            bottom: false,
            child: LayoutBuilder(
              builder: (context, box) {
                // Keep the page to a comfortable width on tablets and desktop.
                final side = math.max(20.0, (box.maxWidth - 600) / 2);
                return StreamBuilder<List<Product>>(
                  stream: _menu,
                  builder: (context, snap) => CustomScrollView(
                    controller: _scroll,
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(side, 4, side, 8),
                        sliver: SliverToBoxAdapter(
                          child: _Header(store: store),
                        ),
                      ),
                      if (store.note.isNotEmpty)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(side, 8, side, 10),
                          sliver: SliverToBoxAdapter(
                            child: _OrderNote(store.note),
                          ),
                        ),
                      if (tabs.length > 1)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(side, 8, side, 4),
                          sliver: SliverToBoxAdapter(
                            child: _TabSwitch(
                              tab: tab,
                              tabs: tabs,
                              onChanged: _showTab,
                            ),
                          ),
                        ),
                      if (tab == _addonsTab && store.addons.isNotEmpty)
                        ..._addonSlivers(store, side)
                      else
                        ..._menuSlivers(context, snap, view, side),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// The search box and filter chips that sit above a list.
  Widget _filters(double side, _FilterBar bar) => SliverPadding(
    padding: EdgeInsets.fromLTRB(side, 4, side, 6),
    sliver: SliverToBoxAdapter(child: bar),
  );

  List<Widget> _addonSlivers(Store store, double side) {
    final groupNames = <String>[
      ...{for (final a in store.addons) a.group.isEmpty ? 'Other' : a.group},
    ];
    final shown = [
      for (final a in store.addons)
        if ((_group == null ||
                (a.group.isEmpty ? 'Other' : a.group) == _group) &&
            matchesQuery('${a.name} ${a.group}', _query))
          a,
    ];
    final narrowed = _group != null || _query.trim().isNotEmpty;
    final groups = <String, List<Addon>>{};
    for (final a in shown) {
      groups.putIfAbsent(a.group.isEmpty ? 'Other' : a.group, () => []).add(a);
    }
    final entries = groups.entries.toList();
    return [
      _filters(
        side,
        _FilterBar(
          controller: _search,
          hint: 'Search add-ons',
          onQuery: (v) => _narrow(() => _query = v),
          chips: groupNames,
          chip: _group,
          onChip: (g) => _narrow(() => _group = g),
          summary: narrowed
              ? '${shown.length} of ${store.addons.length} add-ons'
              : null,
          onClear: _clearFilters,
        ),
      ),
      if (entries.isEmpty)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 24, side, 40),
          sliver: SliverToBoxAdapter(
            child: _Message(
              title: 'No add-ons match.',
              body: 'Try another word, or clear the filters.',
              action: 'Clear filters',
              onAction: _clearFilters,
            ),
          ),
        )
      else
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 0, side, 40),
          sliver: SliverList.builder(
            itemCount: entries.length,
            itemBuilder: (_, i) =>
                _AddonGroup(group: entries[i].key, addons: entries[i].value),
          ),
        ),
    ];
  }

  List<Widget> _menuSlivers(
    BuildContext context,
    AsyncSnapshot<List<Product>> snap,
    Store store,
    double side,
  ) {
    Widget message(Widget child) => SliverPadding(
      padding: EdgeInsets.fromLTRB(side, 24, side, 40),
      sliver: SliverToBoxAdapter(child: child),
    );

    if (snap.hasError) {
      debugPrint('Menu failed to load: ${snap.error}');
      return [
        message(
          _Message(
            title: "Couldn't load the menu.",
            body: 'Check your connection and try again.',
            action: 'Try again',
            onAction: _reload,
          ),
        ),
      ];
    }
    final everything = snap.data;
    // The Food or Beverages filter shows only its own sections.
    final products = everything == null
        ? null
        : [
            for (final p in everything)
              if (store.shows(p.section)) p,
          ];
    if (products == null) {
      return [message(const MenuSkeleton())];
    }
    if (products.isEmpty) {
      return [
        message(
          const _Message(
            title: 'No products yet.',
            body: "This store hasn't added its menu. Check back soon.",
            art: true,
          ),
        ),
      ];
    }

    final sections = {
      for (final p in products)
        if (p.section.isNotEmpty) p.section,
    }.toList();
    // Every section on the menu, across categories: decides which add-on
    // groups are a section's own.
    final menuSections = {for (final p in everything!) p.section};
    final filtered = [
      for (final p in products)
        if ((_section == null || p.section == _section) &&
            (!_availableOnly || p.available) &&
            matchesQuery(
              '${p.name} ${p.section} ${p.tags.join(' ')} ${p.description}',
              _query,
            ))
          p,
    ];
    final narrowed =
        _section != null || _availableOnly || _query.trim().isNotEmpty;
    final filters = _filters(
      side,
      _FilterBar(
        controller: _search,
        hint: 'Search products',
        onQuery: (v) => _narrow(() => _query = v),
        chips: sections,
        chip: _section,
        onChip: (s) => _narrow(() => _section = s),
        availableOnly: _availableOnly,
        onAvailableOnly: products.any((p) => !p.available)
            ? (v) => _narrow(() => _availableOnly = v)
            : null,
        summary: narrowed
            ? '${filtered.length} of ${products.length} products'
            : null,
        onClear: _clearFilters,
      ),
    );
    if (filtered.isEmpty) {
      return [
        filters,
        message(
          _Message(
            title: 'No products match.',
            body: 'Try another word, or clear the filters.',
            action: 'Clear filters',
            onAction: _clearFilters,
          ),
        ),
      ];
    }

    final pages = pageCount(filtered.length, menuPageSize);
    final page = _page.clamp(1, pages);
    final shown = pageOf(filtered, page, menuPageSize);
    // Only this page's pictures are downloaded; the next page's start
    // coming in the background so "Next" shows them at once.
    if (page < pages) {
      prefetchProductPictures(
        _repository!,
        store.id,
        pageOf(filtered, page + 1, menuPageSize),
      );
    }
    final rows = _rows(shown);
    return [
      filters,
      if (pages > 1)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 4, side, 0),
          sliver: SliverToBoxAdapter(
            child: PageControls(
              page: page,
              pages: pages,
              total: filtered.length,
              pageSize: menuPageSize,
              onGo: _goTo,
              top: true,
            ),
          ),
        ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(side, 0, side, pages > 1 ? 12 : 40),
        sliver: SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) => switch (rows[i]) {
            _SectionRow(:final title) => _SectionTitle(title),
            _ProductRow(:final product) => _ProductTile(
              product: product,
              store: store,
              onOpen: () => showProductSheet(
                context,
                // The whole store: the category view's add-ons are cut down.
                store: liveStore,
                product: product,
                menuSections: menuSections,
              ),
            ),
          },
        ),
      ),
      if (pages > 1)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 0, side, 40),
          sliver: SliverToBoxAdapter(
            child: PageControls(
              page: page,
              pages: pages,
              total: filtered.length,
              pageSize: menuPageSize,
              onGo: _goTo,
            ),
          ),
        ),
    ];
  }
}

// ---- what the list is made of ----

sealed class _Row {
  const _Row();
}

class _SectionRow extends _Row {
  const _SectionRow(this.title);
  final String title;
}

class _ProductRow extends _Row {
  const _ProductRow(this.product);
  final Product product;
}

/// Sections in the order their first product appears (the products arrive
/// sorted).
List<_Row> _rows(List<Product> products) {
  final sections = <String, List<Product>>{};
  for (final p in products) {
    sections
        .putIfAbsent(p.section.isEmpty ? 'Other' : p.section, () => [])
        .add(p);
  }
  final rows = <_Row>[];
  for (final MapEntry(:key, :value) in sections.entries) {
    rows.add(_SectionRow(key));
    rows.addAll(value.map(_ProductRow.new));
  }
  return rows;
}

// ---- pieces ----

class _Header extends StatelessWidget {
  const _Header({required this.store});

  final Store store;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final status = openStatus(store, ClockScope.nowOf(context));
    final device = DeviceScope.of(context);
    final call = store.phone.isEmpty
        ? null
        : OutlinedButton.icon(
            onPressed: () => device.call(store.phone),
            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 56)),
            icon: const Icon(Icons.call_outlined, size: 20),
            label: const Text('Call'),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SizedBox(
              width: 92,
              height: 92,
              child: StoreTile(store: store, radius: 24, badgeSize: 38),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    store.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.headlineMedium?.copyWith(
                      color: Brand.navy,
                      height: 1.1,
                    ),
                  ),
                  if (store.label.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (categoryIcon(store.label) case final icon?) ...[
                          Icon(icon, size: 18, color: Brand.royal),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            store.label,
                            style: text.titleMedium?.copyWith(
                              color: Brand.slate,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (status != null) ...[
                    const SizedBox(height: 4),
                    OpenStatusText(status, store: store),
                  ],
                  if (store.hours != null)
                    Text(
                      'Ready in about ${store.prepMinutes} min',
                      style: Brand.text(14, weight: 600, color: Brand.slate),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (store.address.isNotEmpty || call != null) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              if (store.address.isNotEmpty)
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Directions to ${store.name}',
                    value: store.address,
                    excludeSemantics: true,
                    child: Material(
                      color: Brand.skyLight,
                      borderRadius: BorderRadius.circular(16),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => device.openMaps(
                          geo: store.geo,
                          address: store.address,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 56),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                            child: Row(
                              children: [
                                // The pin, in a royal disc.
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Brand.royal,
                                  ),
                                  child: const Icon(
                                    Icons.place_rounded,
                                    size: 22,
                                    color: Brand.paperLight,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Location',
                                        style: Brand.text(
                                          15,
                                          weight: 900,
                                          color: Brand.navy,
                                        ),
                                      ),
                                      Text(
                                        store.address,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Brand.text(
                                          13,
                                          weight: 600,
                                          color: Brand.slate,
                                          height: 1.2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (call != null) ...[
                if (store.address.isNotEmpty) const SizedBox(width: 12),
                call,
              ],
            ],
          ),
        ],
      ],
    );
  }
}

/// What a product is, in full. A description written as a list ("Spaghetti
/// • Lumpia • Sipo Egg") is shown one item per line; on the card such a
/// list sits behind a View button instead (see [_showContents]).
/// The store's terms for ordering (reserve ahead, downpayment, refunds), set
/// apart so they are read before anything is added.
class _OrderNote extends StatelessWidget {
  const _OrderNote(this.note);

  final String note;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        // A warm wash of the bun colour, so it reads as a notice and not as
        // another white field like the search box below it.
        color: const Color(0xFFFFF5EA),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Brand.bun.withValues(alpha: 0.45),
          width: 1.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: Brand.bun.withValues(alpha: 0.22),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.event_available_rounded,
                size: 20,
                color: Color(0xFFB5651D),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Before you order',
                    style: Brand.text(15, weight: 900, color: Brand.navy),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    note,
                    style: Brand.text(
                      14,
                      weight: 600,
                      color: Brand.slate,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The page's main filter, each choice its own button: Food | Beverages |
/// Add-ons, or Products | Add-ons for a store without categories. Each entry
/// is (key, label).
class _TabSwitch extends StatelessWidget {
  const _TabSwitch({
    required this.tab,
    required this.tabs,
    required this.onChanged,
  });

  final String tab;
  final List<(String, String)> tabs;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: SegmentedButton<String>(
      showSelectedIcon: false,
      segments: [
        for (final (key, label) in tabs)
          ButtonSegment(value: key, label: _OneLine(label)),
      ],
      selected: {tab},
      onSelectionChanged: (picked) => onChanged(picked.first),
      style: SegmentedButton.styleFrom(
        foregroundColor: Brand.navy,
        selectedForegroundColor: Brand.paperLight,
        selectedBackgroundColor: Brand.navy,
        backgroundColor: Brand.paperLight,
        side: const BorderSide(color: Brand.mist, width: 1.5),
        textStyle: Brand.text(16, weight: 800),
        minimumSize: const Size.fromHeight(46),
      ),
    ),
  );
}

/// A list heading: the name, then a hairline that fades out to the right.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 26, bottom: 12),
    // The heading takes the room it needs (it wraps only if it must) and
    // the hairline fills what is left.
    child: LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.max(0, box.maxWidth - 40),
            ),
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Brand.text(
                  22,
                  weight: 900,
                  color: Brand.navy,
                  height: 1.15,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Container(
              height: 1.5,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Brand.mist.withValues(alpha: 0.9),
                    Brand.mist.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A label that shrinks a little rather than wrapping.
class _OneLine extends StatelessWidget {
  const _OneLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1));
}

/// One product: its picture, then the name, what it is, and below those the
/// price (or one small price chip per size). The name gets the full width, so
/// long names and big text sizes never squeeze it.
class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.product,
    required this.store,
    required this.onOpen,
  });

  final Product product;
  final Store store;

  /// Opens the product sheet.
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final kind = product.tags.join(' · ');
    // A list of what's inside (a package's dishes) is too long for the card:
    // the card keeps the name and a View button that opens it.
    final hasList = MenuDescription.items(product.description) != null;
    final name = Text(
      product.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: Brand.text(17, weight: 800, color: Brand.ink, height: 1.2),
    );
    final tile = PressScale(
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Picture(product: product, store: store),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (hasList)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: name,
                              ),
                            ),
                            const SizedBox(width: 8),
                            _ViewButton(product: product, onPressed: onOpen),
                          ],
                        )
                      else
                        name,
                      if (kind.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          kind,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Brand.text(
                            13.5,
                            weight: 700,
                            color: Brand.royal,
                          ),
                        ),
                      ],
                      if (product.description.isNotEmpty && !hasList) ...[
                        const SizedBox(height: 4),
                        MenuDescription(product.description),
                      ],
                      SizedBox(height: hasList ? 8 : 10),
                      _Prices(product: product),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: product.available ? tile : Opacity(opacity: 0.62, child: tile),
    );
  }
}

/// "View": opens what's inside a product, such as a package's dishes.
class _ViewButton extends StatelessWidget {
  const _ViewButton({required this.product, required this.onPressed});

  final Product product;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'View what is in ${product.name}',
    excludeSemantics: true,
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: Brand.navy,
        backgroundColor: Brand.paperLight,
        side: const BorderSide(color: Brand.mist, width: 1.5),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
        minimumSize: const Size(0, 36),
        // Still a 48-point target for a finger.
        tapTargetSize: MaterialTapTargetSize.padded,
        textStyle: Brand.text(14, weight: 800),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('View'),
          SizedBox(width: 2),
          Icon(Icons.chevron_right_rounded, size: 20),
        ],
      ),
    ),
  );
}

class _Picture extends StatelessWidget {
  const _Picture({required this.product, required this.store});

  final Product product;
  final Store store;

  @override
  Widget build(BuildContext context) {
    const size = 78.0;
    final shape = BorderRadius.circular(18);
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: store.colors,
        ),
      ),
      child: Center(
        child: Text(
          product.name.isEmpty
              ? '?'
              : product.name.characters.first.toUpperCase(),
          style: Brand.text(26, weight: 900, color: Brand.paperLight),
        ),
      ),
    );
    return ClipRRect(
      borderRadius: shape,
      child: SizedBox(
        width: size,
        height: size,
        child: ProductPicture(
          storeId: store.id,
          product: product,
          placeholder: fallback,
          cacheWidth: 234,
        ),
      ),
    );
  }
}

/// The price: one bold figure, or a small chip per size ("Medium ₱50").
/// A sold-out product shows its badge in the same row.
class _Prices extends StatelessWidget {
  const _Prices({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) {
    final price = Brand.text(17, weight: 900, color: Brand.navy);
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (product.sizes.isEmpty)
          Text(pesos(product.price), style: price)
        else
          for (final s in product.sizes)
            DecoratedBox(
              decoration: BoxDecoration(
                color: Brand.skyLight.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 4,
                ),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${s.name}  ',
                        style: Brand.text(13, weight: 600, color: Brand.slate),
                      ),
                      TextSpan(
                        text: pesos(s.price),
                        style: Brand.text(15, weight: 900, color: Brand.navy),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        if (!product.available) const _SoldOut(),
      ],
    );
  }
}

class _SoldOut extends StatelessWidget {
  const _SoldOut();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xFFFDEAEA),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Text(
        'Sold out',
        style: Brand.text(12, weight: 800, color: const Color(0xFFA32121)),
      ),
    ),
  );
}

/// One group of add-ons as a single card: names down the left, prices lined
/// up down the right, a hairline between rows.
class _AddonGroup extends StatelessWidget {
  const _AddonGroup({required this.group, required this.addons});

  final String group;
  final List<Addon> addons;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(group),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < addons.length; i++) ...[
                if (i > 0)
                  const Divider(
                    height: 1,
                    thickness: 1,
                    indent: 16,
                    endIndent: 16,
                    color: Brand.paperDeep,
                  ),
                _AddonRow(addon: addons[i]),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class _AddonRow extends StatelessWidget {
  const _AddonRow({required this.addon});

  final Addon addon;

  @override
  Widget build(BuildContext context) {
    final free = addon.price == 0;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                addon.name,
                style: Brand.text(
                  16,
                  weight: 700,
                  color: Brand.ink,
                  height: 1.25,
                ),
              ),
            ),
            const SizedBox(width: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: free
                    ? Brand.paperDeep.withValues(alpha: 0.6)
                    : Brand.skyLight,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                child: Text(
                  free ? 'Free' : '+${pesos(addon.price)}',
                  style: free
                      ? Brand.text(14, weight: 700, color: Brand.slate)
                      : Brand.text(15, weight: 900, color: Brand.navy),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A search box with chips under it: one chip per section or group, and
/// optionally "Available only". Says how many results are showing when the
/// list is narrowed.
class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.controller,
    required this.hint,
    required this.onQuery,
    required this.chips,
    required this.chip,
    required this.onChip,
    required this.onClear,
    this.availableOnly = false,
    this.onAvailableOnly,
    this.summary,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onQuery;
  final List<String> chips;
  final String? chip;
  final ValueChanged<String?> onChip;
  final bool availableOnly;

  /// Null hides the "Available only" chip (nothing is sold out).
  final ValueChanged<bool>? onAvailableOnly;

  /// "7 of 42 products", shown only while narrowed.
  final String? summary;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final showChips = chips.length > 1 || onAvailableOnly != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) => TextField(
            controller: controller,
            onChanged: onQuery,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: hint,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: value.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        controller.clear();
                        onQuery('');
                      },
                    ),
            ),
          ),
        ),
        if (showChips) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              children: [
                _FilterChip(
                  label: 'All',
                  selected: chip == null,
                  onTap: () => onChip(null),
                ),
                for (final c in chips)
                  _FilterChip(
                    label: c,
                    selected: chip == c,
                    onTap: () => onChip(chip == c ? null : c),
                  ),
                if (onAvailableOnly != null)
                  _FilterChip(
                    label: 'Available only',
                    selected: availableOnly,
                    onTap: () => onAvailableOnly!(!availableOnly),
                  ),
              ],
            ),
          ),
        ],
        if (summary != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Text(
                  summary!,
                  style: Brand.text(14, weight: 700, color: Brand.slate),
                ),
                const Spacer(),
                TextButton(
                  onPressed: onClear,
                  child: const Text('Clear filters'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? Brand.navy : Brand.paperLight,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? Brand.navy : Brand.mist,
            width: 1.5,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: Text(
                  label,
                  style: Brand.text(
                    15,
                    weight: 800,
                    color: selected ? Brand.paperLight : Brand.navy,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({
    required this.title,
    required this.body,
    this.action,
    this.onAction,
    this.art = false,
  });

  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;

  /// Whether the small storefront drawing sits above the title.
  final bool art;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (art) ...[
        const SimpleStorefrontArt(width: 180),
        const SizedBox(height: 12),
      ],
      Text(
        title,
        textAlign: TextAlign.center,
        style: Brand.text(20, weight: 800, color: Brand.navy),
      ),
      const SizedBox(height: 6),
      Text(
        body,
        textAlign: TextAlign.center,
        style: Brand.text(16, weight: 500, color: Brand.slate),
      ),
      if (action != null) ...[
        const SizedBox(height: 14),
        FilledButton(onPressed: onAction, child: Text(action!)),
      ],
    ],
  );
}
