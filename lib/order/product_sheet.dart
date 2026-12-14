import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../stores/product_data.dart';
import '../stores/store_data.dart';
import '../theme/brand.dart';
import '../widgets/menu_description.dart';
import 'cart.dart';
import 'fit.dart';
import 'order_draft.dart';
import 'start_new_dialog.dart';

/// Longest note a customer can leave the store.
const maxNoteLength = 120;

/// Opens the sheet where a product is customized and added to the order,
/// or, with [editing], where a line of the order is changed.
///
/// [store] must be the whole store (not a category view), and [menuSections]
/// every section name on its menu: together they decide which add-ons fit.
Future<void> showProductSheet(
  BuildContext context, {
  required Store store,
  required Product product,
  required Set<String> menuSections,
  OrderLine? editing,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _ProductSheet(
    store: store,
    product: product,
    addons: addonsFor(store, product, menuSections),
    editing: editing,
  ),
);

class _ProductSheet extends StatefulWidget {
  const _ProductSheet({
    required this.store,
    required this.product,
    required this.addons,
    this.editing,
  });

  final Store store;
  final Product product;
  final List<Addon> addons;
  final OrderLine? editing;

  @override
  State<_ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends State<_ProductSheet> {
  String? _size;

  /// Choice group name -> the options picked in it.
  final _choices = <String, Set<String>>{};
  final _addons = <Addon>{};
  late final _note = TextEditingController(text: widget.editing?.note ?? '');
  late var _qty = widget.editing?.qty ?? 1;

  Product get _product => widget.product;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    if (editing != null) {
      // Only what the product still offers: a size or choice that was
      // removed has to be picked again.
      final size = editing.size?.name;
      if (_product.sizes.any((s) => s.name == size)) _size = size;
      for (final c in editing.choices) {
        final group = _product.choiceGroups
            .where((g) => g.name == c.group)
            .firstOrNull;
        if (group == null || !group.options.any((o) => o.name == c.name)) {
          continue;
        }
        _choices.putIfAbsent(c.group, () => {}).add(c.name);
      }
      for (final a in editing.addons) {
        final match = widget.addons
            .where((x) => x.group == a.group && x.name == a.name)
            .firstOrNull;
        if (match != null) _addons.add(match);
      }
    } else {
      for (final g in _product.choiceGroups) {
        final pick = g.single
            ? g.options.where((o) => o.isDefault).firstOrNull
            : null;
        if (pick != null) _choices[g.name] = {pick.name};
      }
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// What still has to be picked, as the button says it; null when ready.
  String? get _missing {
    if (_product.sizes.isNotEmpty && _size == null) return 'Choose a size';
    for (final g in _product.choiceGroups) {
      if ((_choices[g.name]?.length ?? 0) < g.min) {
        return 'Choose a ${g.name.toLowerCase()}';
      }
    }
    return null;
  }

  OrderLine _line() {
    final size = _product.sizes.where((s) => s.name == _size).firstOrNull;
    return OrderLine(
      id: widget.editing?.id ?? '${DateTime.now().microsecondsSinceEpoch}',
      productId: _product.id,
      name: _product.name,
      basePrice: _product.price,
      size: size == null ? null : ChosenOption('Size', size.name, size.price),
      choices: [
        for (final g in _product.choiceGroups)
          for (final o in g.options)
            if (_choices[g.name]?.contains(o.name) ?? false)
              ChosenOption(g.name, o.name, o.price),
      ],
      addons: [
        for (final a in widget.addons)
          if (_addons.contains(a)) ChosenOption(a.group, a.name, a.price),
      ],
      note: _note.text.trim(),
      qty: _qty,
    );
  }

  Future<void> _submit() async {
    final cart = CartScope.read(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final line = _line();
    final editing = widget.editing;
    if (editing != null) {
      cart.replace(editing.id, line);
      navigator.pop();
      return;
    }
    if (cart.hasOrderElsewhere(widget.store.id)) {
      final start = await confirmStartNew(
        context,
        current: cart.draft!.storeName,
        next: widget.store.name,
      );
      if (!start || !mounted) return;
      cart.startNew(widget.store, line);
    } else if (!cart.canAdd(line)) {
      await _sayFull(context);
      return;
    } else {
      cart.add(widget.store, line);
    }
    navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Added to your order')));
  }

  Future<void> _sayFull(BuildContext context) => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Your order is full'),
      content: const Text(
        'One order holds up to $maxLines different items. Send this one '
        'first, or remove something from it.',
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialog).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final product = _product;
    final missing = _missing;
    final total = _line().unitPrice * _qty;
    final String label;
    if (!product.available) {
      label = 'Sold out';
    } else if (missing != null) {
      label = missing;
    } else {
      label =
          '${widget.editing == null ? 'Add to order' : 'Update item'} · '
          '${pesos(total)}';
    }
    final ready = product.available && missing == null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Photo(product: product, store: widget.store),
                const SizedBox(height: 16),
                Text(
                  product.name,
                  style: Brand.text(24, weight: 900, color: Brand.navy),
                ),
                if (product.tags.isNotEmpty)
                  Text(
                    product.tags.join(' · '),
                    style: Brand.text(14, weight: 700, color: Brand.royal),
                  ),
                if (product.description.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  if (MenuDescription.items(product.description) != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        "What's included",
                        style: Brand.text(15, weight: 900, color: Brand.ink),
                      ),
                    ),
                  MenuDescription(product.description, large: true),
                ],
                if (product.sizes.isNotEmpty)
                  _Group(
                    title: 'Size',
                    required: true,
                    child: RadioGroup<String>(
                      groupValue: _size,
                      onChanged: (v) => setState(() => _size = v),
                      child: Column(
                        children: [
                          for (final s in product.sizes)
                            _RadioRow(value: s.name, price: pesos(s.price)),
                        ],
                      ),
                    ),
                  ),
                for (final g in product.choiceGroups) _choiceGroup(g),
                if (widget.addons.isNotEmpty) ..._addonGroups(),
                _Group(
                  title: 'Note to the store',
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TextField(
                      controller: _note,
                      maxLength: maxNoteLength,
                      maxLengthEnforcement: MaxLengthEnforcement.enforced,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'For example: less ice',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        _Footer(
          qty: _qty,
          onQty: product.available ? (q) => setState(() => _qty = q) : null,
          label: label,
          onPressed: ready ? _submit : null,
        ),
      ],
    );
  }

  Widget _choiceGroup(ChoiceGroup g) {
    final picked = _choices[g.name] ?? const <String>{};
    final String hint;
    if (g.single) {
      hint = g.required ? 'Pick one' : 'Optional';
    } else {
      hint = 'Pick up to ${g.max}';
    }
    if (g.single) {
      return _Group(
        title: g.name,
        hint: hint,
        required: g.required,
        child: RadioGroup<String>(
          groupValue: picked.firstOrNull,
          onChanged: (v) => setState(() => _choices[g.name] = {?v}),
          child: Column(
            children: [
              for (final o in g.options)
                _RadioRow(
                  value: o.name,
                  price: o.price == 0 ? null : '+${pesos(o.price)}',
                ),
            ],
          ),
        ),
      );
    }
    return _Group(
      title: g.name,
      hint: hint,
      child: Column(
        children: [
          for (final o in g.options)
            _CheckRow(
              label: o.name,
              price: o.price == 0 ? null : '+${pesos(o.price)}',
              value: picked.contains(o.name),
              onChanged: !picked.contains(o.name) && picked.length >= g.max
                  ? null
                  : (on) => setState(() {
                      final set = _choices.putIfAbsent(g.name, () => {});
                      on ? set.add(o.name) : set.remove(o.name);
                    }),
            ),
        ],
      ),
    );
  }

  List<Widget> _addonGroups() {
    final groups = <String, List<Addon>>{};
    for (final a in widget.addons) {
      groups
          .putIfAbsent(a.group.isEmpty ? 'Add-ons' : a.group, () => [])
          .add(a);
    }
    return [
      for (final MapEntry(key: name, value: addons) in groups.entries)
        _Group(
          title: name,
          hint: 'Optional',
          child: Column(
            children: [
              for (final a in addons)
                _CheckRow(
                  label: a.name,
                  price: '+${pesos(a.price)}',
                  value: _addons.contains(a),
                  onChanged: (on) =>
                      setState(() => on ? _addons.add(a) : _addons.remove(a)),
                ),
            ],
          ),
        ),
    ];
  }
}

/// The product's picture, big, or its initial on the store's colours.
class _Photo extends StatelessWidget {
  const _Photo({required this.product, required this.store});

  final Product product;
  final Store store;

  @override
  Widget build(BuildContext context) {
    final image = product.image;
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
          product.name.isEmpty ? '?' : product.name.characters.first,
          style: Brand.text(56, weight: 900, color: Brand.paperLight),
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: SizedBox(
        height: 200,
        width: double.infinity,
        child: image == null
            ? fallback
            : Image.memory(
                image,
                fit: BoxFit.cover,
                cacheWidth: 900,
                gaplessPlayback: true,
                semanticLabel: product.name,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

/// A titled group of options in the sheet.
class _Group extends StatelessWidget {
  const _Group({
    required this.title,
    required this.child,
    this.hint,
    this.required = false,
  });

  final String title;
  final String? hint;
  final bool required;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Brand.text(17, weight: 900, color: Brand.ink),
              ),
            ),
            if (required || hint != null)
              Text(
                required ? 'Required' : hint!,
                style: Brand.text(
                  13,
                  weight: 800,
                  color: required ? Brand.royal : Brand.slate,
                ),
              ),
          ],
        ),
        child,
      ],
    ),
  );
}

class _RadioRow extends StatelessWidget {
  const _RadioRow({required this.value, this.price});

  final String value;
  final String? price;

  @override
  Widget build(BuildContext context) => RadioListTile<String>(
    value: value,
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(value, style: Brand.text(16, weight: 700, color: Brand.ink)),
    secondary: price == null
        ? null
        : Text(price!, style: Brand.text(15, weight: 900, color: Brand.navy)),
  );
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.price,
  });

  final String label;
  final String? price;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => CheckboxListTile(
    value: value,
    onChanged: onChanged == null ? null : (v) => onChanged!(v ?? false),
    controlAffinity: ListTileControlAffinity.leading,
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(label, style: Brand.text(16, weight: 700, color: Brand.ink)),
    secondary: price == null
        ? null
        : Text(price!, style: Brand.text(15, weight: 900, color: Brand.navy)),
  );
}

/// Quantity and the button, always in view below the options.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.qty,
    required this.onQty,
    required this.label,
    required this.onPressed,
  });

  final int qty;
  final ValueChanged<int>? onQty;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      boxShadow: [
        BoxShadow(
          color: Brand.navyDark.withValues(alpha: 0.08),
          blurRadius: 12,
          offset: const Offset(0, -3),
        ),
      ],
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            QtyStepper(qty: qty, onChanged: onQty),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: onPressed,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 52),
                  textStyle: Brand.text(16, weight: 900),
                ),
                child: Text(label, textAlign: TextAlign.center),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// − qty +, from 1 to [maxQty] (or from 0 when [allowZero], where − at 1
/// asks to remove).
class QtyStepper extends StatelessWidget {
  const QtyStepper({
    super.key,
    required this.qty,
    required this.onChanged,
    this.allowZero = false,
  });

  final int qty;
  final ValueChanged<int>? onChanged;
  final bool allowZero;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Less',
          onPressed: change == null || qty <= (allowZero ? 0 : 1)
              ? null
              : () => change(qty - 1),
          icon: const Icon(Icons.remove_rounded),
        ),
        SizedBox(
          width: 28,
          child: Text(
            '$qty',
            textAlign: TextAlign.center,
            semanticsLabel: 'Quantity $qty',
            style: Brand.text(18, weight: 900, color: Brand.navy),
          ),
        ),
        IconButton(
          tooltip: 'More',
          onPressed: change == null || qty >= maxQty
              ? null
              : () => change(qty + 1),
          icon: const Icon(Icons.add_rounded),
        ),
      ],
    );
  }
}
