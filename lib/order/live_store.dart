import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../stores/store_data.dart';
import '../stores/store_repository.dart';

/// Follows the store's later changes (hours, add-on prices, terms) while a
/// screen is open, starting from the store it was opened with.
mixin LiveStore<T extends StatefulWidget> on State<T> {
  /// The store as the screen was opened with it (the whole store, not
  /// [Store.forCategory]).
  Store get openedStore;

  Store? _live;
  StoreRepository? _source;
  StreamSubscription<List<Store>>? _changes;

  /// The store as last heard.
  Store get liveStore => _live ?? openedStore;

  /// Starts following the store in [repository]; call from
  /// didChangeDependencies.
  void followStore(StoreRepository repository) {
    if (repository == _source) return;
    _source = repository;
    unawaited(_changes?.cancel());
    _changes = repository.watchStores().listen(
      (stores) {
        final store = stores.where((s) => s.id == openedStore.id).firstOrNull;
        if (store != null && mounted) setState(() => _live = store);
      },
      // The stores' own pages report a lost connection; here the store
      // as last heard stays.
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    super.dispose();
  }
}
