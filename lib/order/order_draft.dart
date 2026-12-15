import 'package:flutter/foundation.dart';

import '../stores/product_data.dart';
import '../stores/store_data.dart';
import 'fit.dart';

/// A choice in words: "50% sugar", "Oat milk"; just the choice when it
/// already names its group ("No ice", not "No ice ice").
String choiceLabel(ChosenOption c) {
  final name = c.name.toLowerCase();
  final group = c.group.trim().toLowerCase();
  final named = group
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .any(
        (w) =>
            RegExp('(^|[^a-z])${RegExp.escape(w)}(\$|[^a-z])').hasMatch(name),
      );
  return named || group.isEmpty ? c.name : '${c.name} $group';
}

/// Something picked for a line: a size, a choice ("Sugar: 50%") or an
/// add-on. For a size [price] is the full price; otherwise it's the extra.
@immutable
class ChosenOption {
  const ChosenOption(this.group, this.name, this.price);

  final String group;
  final String name;

  /// Whole pesos.
  final int price;

  Map<String, Object> toJson() => {
    'group': group,
    'name': name,
    'price': price,
  };

  static ChosenOption fromJson(Object? json) {
    if (json case {
      'group': final String group,
      'name': final String name,
      'price': final int price,
    }) {
      return ChosenOption(group, name, price);
    }
    throw const FormatException('bad option');
  }

  @override
  bool operator ==(Object other) =>
      other is ChosenOption &&
      other.group == group &&
      other.name == name &&
      other.price == price;

  @override
  int get hashCode => Object.hash(group, name, price);
}

/// One item in the order, with what was chosen for it.
@immutable
class OrderLine {
  const OrderLine({
    required this.id,
    required this.productId,
    required this.name,
    required this.basePrice,
    this.size,
    this.choices = const [],
    this.addons = const [],
    this.note = '',
    this.qty = 1,
  });

  /// Tells lines apart on this phone (edit, remove).
  final String id;
  final String productId;
  final String name;

  /// The product's price, used when it has no sizes.
  final int basePrice;
  final ChosenOption? size;
  final List<ChosenOption> choices;
  final List<ChosenOption> addons;

  /// For the store, e.g. "less ice".
  final String note;
  final int qty;

  int get unitPrice =>
      (size?.price ?? basePrice) +
      choices.fold<int>(0, (sum, c) => sum + c.price) +
      addons.fold<int>(0, (sum, a) => sum + a.price);

  int get lineTotal => unitPrice * qty;

  /// Everything chosen, in one line: Large · 50% sugar · Pearls · “less ice”.
  String get summary => [
    ?size?.name,
    for (final c in choices) choiceLabel(c),
    for (final a in addons) a.name,
    if (note.isNotEmpty) '“$note”',
  ].join(' · ');

  /// The same product with the same choices and note (qty aside).
  bool sameAs(OrderLine other) =>
      other.productId == productId &&
      other.size == size &&
      listEquals(other.choices, choices) &&
      listEquals(other.addons, addons) &&
      other.note == note;

  OrderLine copyWith({String? id, int? qty}) => OrderLine(
    id: id ?? this.id,
    productId: productId,
    name: name,
    basePrice: basePrice,
    size: size,
    choices: choices,
    addons: addons,
    note: note,
    qty: qty ?? this.qty,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'productId': productId,
    'name': name,
    'basePrice': basePrice,
    'size': size?.toJson(),
    'choices': [for (final c in choices) c.toJson()],
    'addons': [for (final a in addons) a.toJson()],
    'note': note,
    'qty': qty,
  };

  static OrderLine fromJson(Object? json) {
    if (json
        case {
          'id': final String id,
          'productId': final String productId,
          'name': final String name,
          'basePrice': final int basePrice,
          'choices': final List<Object?> choices,
          'addons': final List<Object?> addons,
          'note': final String note,
          'qty': final int qty,
        }
        when qty > 0) {
      final size = (json as Map)['size'];
      return OrderLine(
        id: id,
        productId: productId,
        name: name,
        basePrice: basePrice,
        size: size == null ? null : ChosenOption.fromJson(size),
        choices: [for (final c in choices) ChosenOption.fromJson(c)],
        addons: [for (final a in addons) ChosenOption.fromJson(a)],
        note: note,
        qty: qty,
      );
    }
    throw const FormatException('bad line');
  }
}

/// The order being built at one store, kept on the phone until it's sent.
@immutable
class OrderDraft {
  const OrderDraft({
    required this.storeId,
    required this.storeName,
    this.orderId,
    this.lines = const [],
  });

  final String storeId;
  final String storeName;

  /// Given when checkout opens, so every attempt to send uses the same id.
  final String? orderId;
  final List<OrderLine> lines;

  /// How many items, counting quantities.
  int get count => lines.fold<int>(0, (sum, l) => sum + l.qty);

  /// At the prices saved with the lines.
  int get total => lines.fold<int>(0, (sum, l) => sum + l.lineTotal);

  OrderDraft copyWith({String? orderId, List<OrderLine>? lines}) => OrderDraft(
    storeId: storeId,
    storeName: storeName,
    orderId: orderId ?? this.orderId,
    lines: lines ?? this.lines,
  );

  Map<String, Object?> toJson() => {
    'storeId': storeId,
    'storeName': storeName,
    'orderId': orderId,
    'lines': [for (final l in lines) l.toJson()],
  };

  /// The saved order, or null when [json] isn't one. Never throws.
  static OrderDraft? fromJson(Object? json) {
    try {
      if (json case {
        'storeId': final String storeId,
        'storeName': final String storeName,
        'lines': final List<Object?> lines,
      }) {
        final orderId = (json as Map)['orderId'];
        return OrderDraft(
          storeId: storeId,
          storeName: storeName,
          orderId: orderId is String ? orderId : null,
          lines: [for (final l in lines) OrderLine.fromJson(l)],
        );
      }
    } on Object {
      return null;
    }
    return null;
  }
}

/// Whether a line can be ordered as it stands.
enum LineState { ok, soldOut, gone, optionsChanged }

/// A line checked against the live menu.
class PricedLine {
  const PricedLine(
    this.line,
    this.state,
    this.unitPrice, {
    this.priceChanged = false,
    this._live,
  });

  final OrderLine line;
  final LineState state;

  /// The live price for one, or the saved one when it can't be priced.
  final int unitPrice;

  /// The live price differs from the one saved with the line.
  final bool priceChanged;

  final OrderLine? _live;

  /// The line with every size, choice and add-on at today's price (the
  /// saved line when it can't be priced).
  OrderLine get live => _live ?? line;

  int get lineTotal => unitPrice * line.qty;
}

/// Checks every line of [draft] against the live [menu] and the whole
/// [store]: gone, sold out, an option no longer offered (or an add-on that
/// no longer fits the item), or its price today.
List<PricedLine> reprice(OrderDraft draft, List<Product> menu, Store store) {
  final byId = {for (final p in menu) p.id: p};
  final sections = {for (final p in menu) p.section};
  PricedLine check(OrderLine line) {
    final product = byId[line.productId];
    if (product == null) {
      return PricedLine(line, LineState.gone, line.unitPrice);
    }
    if (!product.available) {
      return PricedLine(line, LineState.soldOut, line.unitPrice);
    }
    PricedLine changed() =>
        PricedLine(line, LineState.optionsChanged, line.unitPrice);

    ChosenOption? size;
    if (line.size case final saved?) {
      final live = product.sizes.where((s) => s.name == saved.name).firstOrNull;
      if (live == null) return changed();
      size = ChosenOption(saved.group, live.name, live.price);
    } else if (product.sizes.isNotEmpty) {
      return changed();
    }
    final choices = <ChosenOption>[];
    for (final c in line.choices) {
      final group = product.choiceGroups
          .where((g) => g.name == c.group)
          .firstOrNull;
      final option = group?.options.where((o) => o.name == c.name).firstOrNull;
      if (option == null) return changed();
      choices.add(ChosenOption(c.group, c.name, option.price));
    }
    // A group the product now requires, with nothing picked in it.
    for (final g in product.choiceGroups) {
      if (line.choices.where((c) => c.group == g.name).length < g.min) {
        return changed();
      }
    }
    final addons = <ChosenOption>[];
    final fitting = line.addons.isEmpty
        ? const <Addon>[]
        : addonsFor(store, product, sections);
    for (final a in line.addons) {
      final live = fitting
          .where((s) => s.group == a.group && s.name == a.name)
          .firstOrNull;
      if (live == null) return changed();
      addons.add(ChosenOption(a.group, a.name, live.price));
    }
    final current = OrderLine(
      id: line.id,
      productId: line.productId,
      name: line.name,
      basePrice: product.price,
      size: size,
      choices: choices,
      addons: addons,
      note: line.note,
      qty: line.qty,
    );
    return PricedLine(
      line,
      LineState.ok,
      current.unitPrice,
      priceChanged: current.unitPrice != line.unitPrice,
      live: current,
    );
  }

  return [for (final l in draft.lines) check(l)];
}

/// What the order costs: the lines that can be ordered, at live prices.
int pricedTotal(List<PricedLine> lines) => lines.fold<int>(
  0,
  (sum, l) => l.state == LineState.ok ? sum + l.lineTotal : sum,
);

/// There's something to order and every line can be ordered.
bool canCheckOut(List<PricedLine> lines) =>
    lines.isNotEmpty && lines.every((l) => l.state == LineState.ok);
