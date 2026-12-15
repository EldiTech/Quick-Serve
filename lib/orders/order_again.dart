import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../order/cart.dart';
import '../order/order_bar.dart';
import '../order/order_draft.dart';
import '../order/order_record.dart';
import '../order/order_screen.dart';
import '../order/start_new_dialog.dart';
import '../stores/product_data.dart';
import '../stores/store_data.dart';
import '../stores/store_repository.dart';

/// Why an item of an old order couldn't be ordered again.
enum LeftOutReason { soldOut, gone, optionsChanged, full }

/// An old order rebuilt against today's menu: what can be ordered, at
/// today's prices, and what was left out.
@immutable
class RebuiltOrder {
  const RebuiltOrder(this.lines, this.leftOut);

  final List<OrderLine> lines;
  final List<(String name, LeftOutReason why)> leftOut;
}

/// Each item of [order] as an [OrderLine] (a new id from [newLineId]; the
/// same product, size, choices, add-ons, note and quantity), checked by
/// [reprice] against [menu] and [store]: one that can be ordered comes back
/// at today's prices; one sold out, gone or with options that no longer
/// exist is left out.
RebuiltOrder rebuildLines(
  OrderRecord order,
  Store store,
  List<Product> menu, {
  required String Function() newLineId,
}) {
  final draft = OrderDraft(
    storeId: store.id,
    storeName: store.name,
    lines: [
      for (final item in order.items)
        OrderLine(
          id: newLineId(),
          productId: item.productId,
          name: item.name,
          basePrice: item.unitPrice,
          size: item.size,
          choices: item.choices,
          addons: item.addons,
          note: item.note,
          qty: item.qty,
        ),
    ],
  );
  final lines = <OrderLine>[];
  final leftOut = <(String, LeftOutReason)>[];
  for (final priced in reprice(draft, menu, store)) {
    final name = priced.line.name;
    switch (priced.state) {
      case LineState.ok:
        lines.add(priced.live);
      case LineState.soldOut:
        leftOut.add((name, LeftOutReason.soldOut));
      case LineState.gone:
        leftOut.add((name, LeftOutReason.gone));
      case LineState.optionsChanged:
        leftOut.add((name, LeftOutReason.optionsChanged));
    }
  }
  return RebuiltOrder(lines, leftOut);
}

String _why(LeftOutReason why) => switch (why) {
  LeftOutReason.soldOut => '(sold out)',
  LeftOutReason.gone => '(no longer on the menu)',
  LeftOutReason.optionsChanged => '(options changed)',
  LeftOutReason.full => '(your order is full)',
};

/// What Order again says: "Added 3 items." (counting quantities), then
/// " Left out: Iced Latte (sold out), Ham Roll (no longer on the menu)."
/// when something was; or "None of these items are available right now."
/// when nothing was added.
String orderAgainMessage(int addedQty, List<(String, LeftOutReason)> leftOut) {
  if (addedQty <= 0) return 'None of these items are available right now.';
  final added = 'Added ${itemCount(addedQty)}.';
  if (leftOut.isEmpty) return added;
  final names = [for (final (name, why) in leftOut) '$name ${_why(why)}'];
  return '$added Left out: ${names.join(', ')}.';
}

/// How long the menu may take to load.
const _menuTimeout = Duration(seconds: 15);

/// Puts [order]'s items into the order being built at [store], at today's
/// prices, and opens it with a message saying what was added and what was
/// left out. Another store's unsent order is only replaced if the customer
/// agrees; when nothing can be added, the cart is left as it was.
Future<void> orderAgain(
  BuildContext context,
  OrderRecord order,
  Store store,
) async {
  final menus = StoreScope.of(context);
  final cart = CartScope.read(context);
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  void say(String message) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  final List<Product> menu;
  try {
    menu = await menus.watchMenu(store.id).first.timeout(_menuTimeout);
  } on Object catch (e) {
    debugPrint('Menu for Order again failed to load: $e');
    say("Couldn't load the menu. Check your connection and try again.");
    return;
  }
  var n = 0;
  final rebuilt = rebuildLines(
    order,
    store,
    menu,
    // Lines made in the same microsecond still get different ids.
    newLineId: () => '${DateTime.now().microsecondsSinceEpoch}-${n++}',
  );
  if (rebuilt.lines.isEmpty) {
    say(orderAgainMessage(0, rebuilt.leftOut));
    return;
  }
  if (!context.mounted) return;

  final leftOut = [...rebuilt.leftOut];
  var added = 0;
  var lines = rebuilt.lines;
  if (cart.draft case final draft? when cart.hasOrderElsewhere(store.id)) {
    final start = await confirmStartNew(
      context,
      current: draft.storeName,
      next: store.name,
    );
    if (!start) return;
    cart.startNew(store, lines.first);
    added += cart.draft?.count ?? 0;
    lines = lines.sublist(1);
  }
  for (final line in lines) {
    if (cart.canAdd(line)) {
      // Counted as it lands: a line already at the most per line takes
      // fewer, or none.
      final before = cart.draft?.count ?? 0;
      cart.add(store, line);
      final fitted = (cart.draft?.count ?? 0) - before;
      added += fitted;
      if (fitted == 0) leftOut.add((line.name, LeftOutReason.full));
    } else {
      leftOut.add((line.name, LeftOutReason.full));
    }
  }
  unawaited(
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => OrderScreen(store: store)),
    ),
  );
  say(orderAgainMessage(added, leftOut));
}
