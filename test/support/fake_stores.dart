import 'dart:async';
import 'dart:typed_data';

import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';
import 'package:quickserve/stores/store_repository.dart';

/// Stores, menus and pictures in memory. Every watch gives the current value
/// at once and again after every change.
class FakeStoreRepository implements StoreRepository {
  FakeStoreRepository({
    this.stores = const [],
    Map<String, List<Product>> menus = const {},
    Map<String, Uint8List> images = const {},
  }) : menus = {...menus},
       images = {...images};

  /// The stores now; change them with [setStores].
  List<Store> stores;

  /// Menus by store id.
  final Map<String, List<Product>> menus;

  /// Pictures by `storeId/imageId`.
  final Map<String, Uint8List> images;

  /// While set, menus fail to load.
  var menuFails = false;

  final _changes = StreamController<void>.broadcast(sync: true);

  /// Replaces the stores and tells every listener.
  void setStores(List<Store> stores) {
    this.stores = stores;
    _changes.add(null);
  }

  /// Replaces a store's menu and tells every listener.
  void setMenu(String storeId, List<Product> menu) {
    menus[storeId] = menu;
    _changes.add(null);
  }

  Stream<T> _watch<T>(T Function() read, {bool Function()? fails}) {
    late final StreamController<T> controller;
    StreamSubscription<void>? changes;
    void push() {
      if (fails?.call() ?? false) {
        controller.addError(StateError('offline'));
      } else {
        controller.add(read());
      }
    }

    controller = StreamController<T>(
      onListen: () {
        push();
        changes = _changes.stream.listen((_) => push());
      },
      // Not handing back the cancel's future: .first would then wait on the
      // real event loop, which a widget test's fake clock never turns.
      onCancel: () => unawaited(changes?.cancel()),
    );
    return controller.stream;
  }

  @override
  Stream<List<Store>> watchStores() => _watch(() => stores);

  @override
  Stream<List<Product>> watchMenu(String storeId) =>
      _watch(() => menus[storeId] ?? const [], fails: () => menuFails);

  @override
  Future<Uint8List?> image(String storeId, String imageId) async =>
      images['$storeId/$imageId'];
}

/// Stores and a menu that arrive only when the test adds them to [stores]
/// or [menu]: for what shows while they load.
class HeldStoreRepository implements StoreRepository {
  final stores = StreamController<List<Store>>.broadcast();
  final menu = StreamController<List<Product>>.broadcast();

  @override
  Stream<List<Store>> watchStores() => stores.stream;

  @override
  Stream<List<Product>> watchMenu(String storeId) => menu.stream;

  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;
}
