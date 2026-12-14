import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../stores/store_data.dart';
import 'order_draft.dart';

/// Most of one item a line can hold.
const maxQty = 20;

/// Most different items (lines) one order can hold (firestore.rules).
const maxLines = 50;

/// Where the order being built is kept between launches.
abstract interface class CartStorage {
  Future<String?> read();

  /// Saves [json]; null removes the saved order.
  Future<void> write(String? json);
}

/// Keeps nothing: for tests and previews that don't care.
class NoCartStorage implements CartStorage {
  const NoCartStorage();

  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String? json) async {}
}

/// Keeps the order in memory, as if on a phone that never closes the app.
class MemoryCartStorage implements CartStorage {
  String? saved;

  @override
  Future<String?> read() async => saved;

  @override
  Future<void> write(String? json) async => saved = json;
}

/// The phone's own storage.
class PrefsCartStorage implements CartStorage {
  static const key = 'order_draft_v1';

  @override
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(key);

  @override
  Future<void> write(String? json) async {
    final prefs = await SharedPreferences.getInstance();
    if (json == null) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, json);
    }
  }
}

/// The one order being built, at one store. Every change is saved.
class CartController extends ChangeNotifier {
  CartController(this._storage);

  final CartStorage _storage;
  OrderDraft? _draft;

  /// Set once anything changes, so a slow [load] can't undo it.
  var _changed = false;

  OrderDraft? get draft => _draft;
  int get count => _draft?.count ?? 0;
  int get total => _draft?.total ?? 0;

  /// Picks up the order saved last time. A saved value that can't be read
  /// is removed and the order starts empty.
  Future<void> load() async {
    String? saved;
    try {
      saved = await _storage.read();
    } on Object catch (e) {
      debugPrint('Saved order unreadable: $e');
    }
    if (_changed || saved == null) return;
    OrderDraft? draft;
    try {
      draft = OrderDraft.fromJson(jsonDecode(saved));
    } on FormatException {
      draft = null;
    }
    if (draft == null || draft.lines.isEmpty) {
      unawaited(_storage.write(null));
      return;
    }
    // Within the limits, whatever was saved.
    _draft = draft.copyWith(
      lines: [
        for (final l in draft.lines.take(maxLines))
          l.copyWith(qty: l.qty.clamp(1, maxQty)),
      ],
    );
    notifyListeners();
  }

  /// An order is in progress at a store other than [storeId].
  bool hasOrderElsewhere(String storeId) =>
      _draft != null && _draft!.storeId != storeId;

  /// [line] fits in the order: it's more of an item already in it, or
  /// there's room for another ([maxLines]).
  bool canAdd(OrderLine line) {
    final lines = _draft?.lines ?? const <OrderLine>[];
    return lines.length < maxLines || lines.any((l) => l.sameAs(line));
  }

  /// Adds [line] to the order at [store], merging it into an identical line.
  /// Throws [StateError] when the order is for another store (ask first,
  /// then [startNew]) or full (see [canAdd]).
  void add(Store store, OrderLine line) {
    final draft = _draft;
    if (draft == null) return startNew(store, line);
    if (draft.storeId != store.id) {
      throw StateError('The order is for ${draft.storeName}');
    }
    if (!canAdd(line)) throw StateError('The order is full');
    final same = draft.lines.indexWhere((l) => l.sameAs(line));
    final lines = [...draft.lines];
    if (same < 0) {
      lines.add(line.copyWith(qty: line.qty.clamp(1, maxQty)));
    } else {
      final merged = (lines[same].qty + line.qty).clamp(1, maxQty);
      lines[same] = lines[same].copyWith(qty: merged);
    }
    _set(draft.copyWith(lines: lines));
  }

  /// Drops any order in progress and starts one at [store] with [line].
  void startNew(Store store, OrderLine line) => _set(
    OrderDraft(
      storeId: store.id,
      storeName: store.name,
      lines: [line.copyWith(qty: line.qty.clamp(1, maxQty))],
    ),
  );

  /// Puts [line] where the line [lineId] was (after editing it).
  void replace(String lineId, OrderLine line) =>
      _edit(lineId, (_) => line.copyWith(qty: line.qty.clamp(1, maxQty)));

  /// 0 removes the line.
  void setQty(String lineId, int qty) => qty <= 0
      ? remove(lineId)
      : _edit(lineId, (l) => l.copyWith(qty: qty.clamp(1, maxQty)));

  void remove(String lineId) {
    final draft = _draft;
    if (draft == null) return;
    final lines = [
      for (final l in draft.lines)
        if (l.id != lineId) l,
    ];
    _set(lines.isEmpty ? null : draft.copyWith(lines: lines));
  }

  void clear() => _set(null);

  /// The id this order will be sent under, made once with [newId] and
  /// kept, so a retry can never send it twice.
  String ensureOrderId(String Function() newId) {
    final draft = _draft!;
    if (draft.orderId case final id?) return id;
    final id = newId();
    _set(draft.copyWith(orderId: id));
    return id;
  }

  void _edit(String lineId, OrderLine Function(OrderLine) change) {
    final draft = _draft;
    if (draft == null) return;
    _set(
      draft.copyWith(
        lines: [for (final l in draft.lines) l.id == lineId ? change(l) : l],
      ),
    );
  }

  void _set(OrderDraft? draft) {
    _changed = true;
    _draft = draft;
    notifyListeners();
    unawaited(
      _storage
          .write(draft == null ? null : jsonEncode(draft.toJson()))
          .catchError((Object e) => debugPrint('Order not saved: $e')),
    );
  }
}

/// Hands the [CartController] down the tree and loads the saved order.
class CartScope extends StatefulWidget {
  const CartScope({super.key, required this.storage, required this.child});

  final CartStorage storage;
  final Widget child;

  /// Used when no [CartScope] is above: keeps nothing between launches.
  static final _fallback = CartController(const NoCartStorage());

  /// The cart, rebuilding [context] whenever it changes.
  static CartController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CartInherited>()?.notifier ??
      _fallback;

  /// The cart, without listening (for button handlers).
  static CartController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_CartInherited>()?.notifier ??
      _fallback;

  @override
  State<CartScope> createState() => _CartScopeState();
}

class _CartScopeState extends State<CartScope> {
  late final _cart = CartController(widget.storage);

  @override
  void initState() {
    super.initState();
    unawaited(_cart.load());
  }

  @override
  void dispose() {
    _cart.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _CartInherited(notifier: _cart, child: widget.child);
}

class _CartInherited extends InheritedNotifier<CartController> {
  const _CartInherited({required super.notifier, required super.child});
}
