import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import '../firebase_options.dart';
import '../widgets/stores_empty_state.dart';
import 'product_data.dart';
import 'store_data.dart';

/// Where the app gets its stores from.
abstract interface class StoreRepository {
  /// Every store, sorted by `order` then name, re-emitted on every change.
  Stream<List<Store>> watchStores();

  /// A store's products, sorted by `order` then name, re-emitted on every
  /// change. Pictures are not included: see [Product.imageId] and [image].
  Stream<List<Product>> watchMenu(String storeId);

  /// A picture from `stores/{storeId}/images/{imageId}` (a product's, or the
  /// GCash QR); null when it's missing or can't be loaded.
  Future<Uint8List?> image(String storeId, String imageId);
}

/// Live stores from the Firestore `stores` collection.
class FirestoreStoreRepository implements StoreRepository {
  FirestoreStoreRepository([FirebaseFirestore? db])
    : _db =
          db ??
          FirebaseFirestore.instanceFor(
            app: Firebase.app(),
            databaseId: firestoreDatabaseId,
          );

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _stores =>
      _db.collection('stores');

  /// The one live listener on the stores, shared by every screen, so the
  /// list is already in hand when a screen opens.
  StreamSubscription<List<Store>>? _source;
  final _updates = StreamController<List<Store>>.broadcast();
  List<Store>? _latest;
  Completer<void>? _firstAnswer;

  /// The stores as last heard, or null before the first answer.
  List<Store>? get latestStores => _latest;

  /// Starts listening to the stores, if nothing is yet. Completes at the
  /// first answer (the list, or an error). Called behind the splash, so
  /// Firestore's start-up work and the first list land there rather than
  /// while Home is fading in.
  Future<void> warmUp() {
    if (_source == null) {
      final first = _firstAnswer = Completer<void>();
      _source = _stores
          .snapshots()
          .map((snap) {
            // Sorted here rather than with orderBy, which would silently
            // drop any document that lacks an `order` field.
            return [
              for (final doc in snap.docs) Store.fromMap(doc.id, doc.data()),
            ]..sort((a, b) {
              final byOrder = a.order.compareTo(b.order);
              return byOrder != 0 ? byOrder : a.name.compareTo(b.name);
            });
          })
          .listen(
            (stores) {
              _latest = stores;
              _updates.add(stores);
              if (!first.isCompleted) first.complete();
            },
            onError: (Object error, StackTrace stack) {
              _updates.addError(error, stack);
              if (!first.isCompleted) first.complete();
              // A failed listener is finished: the next watchStores()
              // (the Refresh button) starts a new one.
              _source?.cancel();
              _source = null;
            },
          );
    }
    return _firstAnswer!.future;
  }

  /// Later changes only: the list in hand now is [latestStores].
  @override
  Stream<List<Store>> watchStores() {
    unawaited(warmUp());
    return _updates.stream;
  }

  /// The menu's words only: each product names its picture by
  /// [Product.imageId], and the picture is fetched with [image] when the
  /// product comes on screen. A menu of 200 products costs 200 small
  /// documents, not 200 pictures.
  @override
  Stream<List<Product>> watchMenu(String storeId) {
    if (storeId.isEmpty) return Stream.value(const []);
    return _stores
        .doc(storeId)
        .collection('menu')
        .snapshots()
        .map(
          (snap) =>
              [for (final d in snap.docs) Product.fromMap(d.id, d.data())]
                ..sort((a, b) {
                  final byOrder = a.order.compareTo(b.order);
                  return byOrder != 0 ? byOrder : a.name.compareTo(b.name);
                }),
        );
  }

  /// Pictures never change once stored (a new one gets a new id), so each
  /// is fetched once; asking again while it is on its way waits for the same
  /// download.
  final _images = <String, Uint8List>{};
  final _fetching = <String, Future<Uint8List?>>{};

  @override
  Future<Uint8List?> image(String storeId, String imageId) async {
    final key = '$storeId/$imageId';
    if (_images[key] case final bytes?) return bytes;
    if (storeId.isEmpty || imageId.isEmpty) return null;
    return _fetching[key] ??= _fetch(
      storeId,
      imageId,
      key,
    ).whenComplete(() => _fetching.remove(key));
  }

  Future<Uint8List?> _fetch(String storeId, String imageId, String key) async {
    try {
      final snap = await _stores
          .doc(storeId)
          .collection('images')
          .doc(imageId)
          .get()
          .timeout(const Duration(seconds: 15));
      final bytes = snap.data()?['data'];
      if (bytes is Blob) {
        // A long visit across many stores keeps only the latest few hundred.
        if (_images.length >= 300) _images.remove(_images.keys.first);
        return _images[key] = bytes.bytes;
      }
    } on Object catch (e) {
      debugPrint('Picture failed to load: $e');
    }
    return null;
  }
}

/// The built-in placeholder list; used when Firebase isn't available.
class PlaceholderStoreRepository implements StoreRepository {
  const PlaceholderStoreRepository();

  @override
  Stream<List<Store>> watchStores() => Stream.value(placeholderStores);

  @override
  Stream<List<Product>> watchMenu(String storeId) => Stream.value(const []);

  @override
  Future<Uint8List?> image(String storeId, String imageId) async => null;
}

/// The stores [repository] already has, without waiting: the placeholders,
/// or the live list once it has arrived; null when there's none yet.
List<Store>? storesInHand(StoreRepository repository) => switch (repository) {
  PlaceholderStoreRepository() => placeholderStores,
  FirestoreStoreRepository(:final latestStores) => latestStores,
  _ => null,
};

/// Hands a [StoreRepository] down the tree. Without one above it,
/// [StoreScope.of] returns the placeholders, so screens work in tests and
/// previews without Firebase.
class StoreScope extends InheritedWidget {
  const StoreScope({super.key, required this.repository, required super.child});

  final StoreRepository repository;

  static StoreRepository of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()?.repository ??
      const PlaceholderStoreRepository();

  @override
  bool updateShouldNotify(StoreScope oldWidget) =>
      repository != oldWidget.repository;
}

/// Listens to the stores and builds [builder] with them, with brand-styled
/// loading, error and empty states in between.
class StoresBuilder extends StatefulWidget {
  const StoresBuilder({
    super.key,
    required this.builder,
    this.sliver = false,
    this.fullScreen = false,
    this.placeholder,
  });

  final Widget Function(BuildContext context, List<Store> stores) builder;

  /// Shown while the first list loads, shaped like what it will be; a
  /// spinner when null.
  final Widget? placeholder;

  /// Wrap the states for a CustomScrollView.
  final bool sliver;

  /// Show the empty and error states as the big illustrated screen with a
  /// Refresh button, for a screen that has nothing else on it. Off, they are
  /// a single line, for use inside a longer page.
  final bool fullScreen;

  @override
  State<StoresBuilder> createState() => _StoresBuilderState();
}

class _StoresBuilderState extends State<StoresBuilder> {
  StoreRepository? _repository;
  late Stream<List<Store>> _stores;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = StoreScope.of(context);
    if (repository != _repository) {
      _repository = repository;
      _stores = repository.watchStores();
    }
  }

  /// Asks for the stores again from scratch (the Refresh button).
  void _reload() => setState(() => _stores = _repository!.watchStores());

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Store>>(
      stream: _stores,
      // Stores already in hand show at once: no spinner flash.
      initialData: storesInHand(_repository!),
      builder: (context, snap) {
        if (snap.hasError) {
          debugPrint('Stores failed to load: ${snap.error}');
          if (widget.fullScreen) {
            return _state(
              StoresEmptyState(
                title: "Couldn't load stores.",
                message: 'Check your connection and try again.',
                actionLabel: 'Try again',
                onAction: _reload,
              ),
            );
          }
          return _state(
            const StoresInlineState(
              title: "Couldn't load stores.",
              message: 'Check your connection and try again.',
            ),
          );
        }
        final stores = snap.data;
        if (stores == null) {
          return _state(
            widget.placeholder ??
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
          );
        }
        if (stores.isEmpty) {
          if (widget.fullScreen) {
            return _state(StoresEmptyState(onAction: _reload));
          }
          return _state(const StoresInlineState());
        }
        return widget.builder(context, stores);
      },
    );
  }

  Widget _state(Widget child) =>
      widget.sliver ? SliverToBoxAdapter(child: child) : child;
}
