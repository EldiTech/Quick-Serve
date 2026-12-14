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

  /// A store's products, sorted by `order` then name, with their pictures,
  /// re-emitted on every change.
  Stream<List<Product>> watchMenu(String storeId);

  /// A picture from `stores/{storeId}/images/{imageId}` (the GCash QR);
  /// null when it's missing or can't be loaded.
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

  @override
  Stream<List<Product>> watchMenu(String storeId) {
    if (storeId.isEmpty) return Stream.value(const []);
    final store = _stores.doc(storeId);
    final pictures = <String, Uint8List>{};
    return store.collection('menu').snapshots().asyncMap((snap) async {
      final wanted = <String>{for (final d in snap.docs) ?_pictureId(d.data())};
      final missing = wanted.where((id) => !pictures.containsKey(id)).toList();
      if (missing.isNotEmpty) await _loadPictures(store, missing, pictures);
      return [
        for (final d in snap.docs)
          Product.fromMap(
            d.id,
            d.data(),
            image: pictures[_pictureId(d.data())],
          ),
      ]..sort((a, b) {
        final byOrder = a.order.compareTo(b.order);
        return byOrder != 0 ? byOrder : a.name.compareTo(b.name);
      });
    });
  }

  /// The id of the picture a product points at, if any.
  static String? _pictureId(Map<String, dynamic> data) {
    final image = data['image'];
    return image is Map && image['id'] is String ? image['id'] as String : null;
  }

  /// Fetches pictures into [into]. A few are read one by one; a lot at once
  /// are cheaper as a single read of the whole folder. A picture that can't
  /// be read is skipped: the product still shows, just without it.
  Future<void> _loadPictures(
    DocumentReference<Map<String, dynamic>> store,
    List<String> ids,
    Map<String, Uint8List> into,
  ) async {
    void keep(String id, Map<String, dynamic>? data) {
      final bytes = data?['data'];
      if (bytes is Blob) into[id] = bytes.bytes;
    }

    try {
      if (ids.length > 8) {
        final all = await store.collection('images').get();
        for (final d in all.docs) {
          keep(d.id, d.data());
        }
      } else {
        final docs = await Future.wait(
          ids.map((id) => store.collection('images').doc(id).get()),
        );
        for (final d in docs) {
          keep(d.id, d.data());
        }
      }
    } on Object catch (e) {
      debugPrint('Product pictures failed to load: $e');
    }
  }

  /// Pictures never change once stored (a new one gets a new id), so each
  /// is fetched once.
  final _images = <String, Uint8List>{};

  @override
  Future<Uint8List?> image(String storeId, String imageId) async {
    final key = '$storeId/$imageId';
    if (_images[key] case final bytes?) return bytes;
    if (storeId.isEmpty || imageId.isEmpty) return null;
    try {
      final snap = await _stores
          .doc(storeId)
          .collection('images')
          .doc(imageId)
          .get()
          .timeout(const Duration(seconds: 15));
      final bytes = snap.data()?['data'];
      if (bytes is Blob) return _images[key] = bytes.bytes;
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
  });

  final Widget Function(BuildContext context, List<Store> stores) builder;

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
