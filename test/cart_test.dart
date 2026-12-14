import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/order/cart.dart';
import 'package:quickserve/order/order_draft.dart';
import 'package:quickserve/stores/store_data.dart';

const _colors = [Color(0xFF3F74CC), Color(0xFF1D4FA3)];
const _drip = Store('Drip & Co', 'Beverages', _colors, id: 'drip-and-co');
const _papa = Store("Papa Chef's", 'Food', _colors, id: 'papa-chefs');

OrderLine _line(String id, {String product = 'latte', int qty = 1}) =>
    OrderLine(
      id: id,
      productId: product,
      name: product,
      basePrice: 50,
      qty: qty,
    );

void main() {
  _limits();
  test('the order survives closing the app', () async {
    final storage = MemoryCartStorage();
    final cart = CartController(storage)..add(_drip, _line('a'));
    await pumpEventQueue();
    final reopened = CartController(storage);
    await reopened.load();
    expect(reopened.draft!.storeName, 'Drip & Co');
    expect(reopened.draft!.lines.single.productId, 'latte');
    expect(cart.count, 1);
  });

  test('a corrupted saved order starts empty and is removed', () async {
    final storage = MemoryCartStorage()..saved = '{not json';
    final cart = CartController(storage);
    await cart.load();
    expect(cart.draft, isNull);
    expect(storage.saved, isNull);
  });

  test('the same item twice becomes one line; qty stops at 20', () {
    final cart = CartController(MemoryCartStorage())
      ..add(_drip, _line('a'))
      ..add(_drip, _line('b'));
    expect(cart.draft!.lines.single.qty, 2);
    cart
      ..clear()
      ..add(_drip, _line('a', qty: 15))
      ..add(_drip, _line('b', qty: 10));
    expect(cart.draft!.lines.single.qty, 20);
  });

  test('another store: add refuses, startNew replaces', () {
    final cart = CartController(MemoryCartStorage())..add(_papa, _line('a'));
    expect(cart.hasOrderElsewhere('drip-and-co'), isTrue);
    expect(cart.hasOrderElsewhere('papa-chefs'), isFalse);
    expect(() => cart.add(_drip, _line('b')), throwsStateError);
    cart.startNew(_drip, _line('c', product: 'mocha'));
    expect(cart.draft!.storeId, 'drip-and-co');
    expect(cart.draft!.lines.single.productId, 'mocha');
  });

  test('qty 0 or removing the last line empties the order', () {
    final cart = CartController(MemoryCartStorage())
      ..add(_drip, _line('a'))
      ..add(_drip, _line('b', product: 'mocha'));
    cart.setQty('a', 0);
    expect(cart.draft!.lines.single.id, 'b');
    cart.setQty('b', 99);
    expect(cart.draft!.lines.single.qty, 20);
    cart.remove('b');
    expect(cart.draft, isNull);
    expect(cart.count, 0);
    expect(cart.total, 0);
  });

  test('replace swaps a line in place', () {
    final cart = CartController(MemoryCartStorage())
      ..add(_drip, _line('a'))
      ..add(_drip, _line('b', product: 'mocha'));
    cart.replace('a', _line('a', product: 'tea', qty: 3));
    expect(cart.draft!.lines.map((l) => l.productId), ['tea', 'mocha']);
  });

  test('the order id is given once and kept', () async {
    final storage = MemoryCartStorage();
    final cart = CartController(storage)..add(_drip, _line('a'));
    var n = 0;
    String next() => 'id${++n}';
    final first = cart.ensureOrderId(next);
    expect(cart.ensureOrderId(next), first);
    await pumpEventQueue();
    final reopened = CartController(storage);
    await reopened.load();
    expect(reopened.draft!.orderId, first);
  });

  test('changes notify listeners', () {
    final cart = CartController(MemoryCartStorage());
    var heard = 0;
    cart.addListener(() => heard++);
    cart
      ..add(_drip, _line('a'))
      ..clear();
    expect(heard, 2);
  });
}

void _limits() {
  test('a saved quantity over 20 comes back as 20', () async {
    final storage = MemoryCartStorage()
      ..saved = jsonEncode(
        OrderDraft(
          storeId: 'drip-and-co',
          storeName: 'Drip & Co',
          lines: [_line('a', qty: 35)],
        ).toJson(),
      );
    final cart = CartController(storage);
    await cart.load();
    expect(cart.draft!.lines.single.qty, maxQty);
  });

  test('an order holds at most 50 different items', () {
    final cart = CartController(MemoryCartStorage());
    for (var i = 0; i < maxLines; i++) {
      cart.add(_drip, _line('l$i', product: 'p$i'));
    }
    expect(cart.canAdd(_line('new', product: 'more')), isFalse);
    // More of an item already in the order still fits.
    expect(cart.canAdd(_line('again', product: 'p3')), isTrue);
    expect(
      () => cart.add(_drip, _line('new', product: 'more')),
      throwsStateError,
    );
    expect(cart.draft!.lines, hasLength(maxLines));
  });

  test('a saved order of more than 50 items keeps the first 50', () async {
    final storage = MemoryCartStorage()
      ..saved = jsonEncode(
        OrderDraft(
          storeId: 'drip-and-co',
          storeName: 'Drip & Co',
          lines: [for (var i = 0; i < 60; i++) _line('l$i', product: 'p$i')],
        ).toJson(),
      );
    final cart = CartController(storage);
    await cart.load();
    expect(cart.draft!.lines, hasLength(maxLines));
    expect(cart.draft!.lines.last.id, 'l49');
  });
}
