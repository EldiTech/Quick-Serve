import 'dart:async';

import 'package:quickserve/device/device_services.dart';
import 'package:quickserve/order/order_repository.dart';
import 'package:quickserve/store_side/owner_repository.dart';

typedef FakeInvite = ({String storeId, DateTime expiresAt, String? usedBy});

typedef GcashSave = ({
  String storeId,
  PickedImage? qr,
  String number,
  String name,
  String storeName,
});

/// Store owners in memory, following the same claim rules as Firestore.
class FakeOwnerRepository implements OwnerRepository {
  FakeOwnerRepository({
    Map<String, List<String>> storesByUid = const {},
    Map<String, FakeInvite> invites = const {},
    Map<String, String> qrByStore = const {},
  }) : storesByUid = {
         for (final MapEntry(:key, :value) in storesByUid.entries)
           key: [...value],
       },
       invites = {...invites},
       qrByStore = {...qrByStore};

  /// The stores each person owns.
  final Map<String, List<String>> storesByUid;

  /// Invite codes, by code.
  final Map<String, FakeInvite> invites;

  /// Each store's current GCash QR picture id.
  final Map<String, String> qrByStore;

  /// Menu switches written, by `storeId/productId`.
  final availability = <String, bool>{};

  /// Pause switches written, by store id.
  final paused = <String, bool>{};

  /// GCash details saved, in order.
  final gcash = <GcashSave>[];

  /// The next write fails as if offline.
  var failNext = false;

  /// The next claim fails as if offline.
  var claimFailsOffline = false;

  var _nextQr = 0;
  final _changes = StreamController<void>.broadcast(sync: true);

  void _failIfAsked() {
    if (failNext) {
      failNext = false;
      throw const OwnerException(notSavedMessage);
    }
  }

  @override
  Stream<List<String>> watchMyStores(String uid) {
    late final StreamController<List<String>> controller;
    StreamSubscription<void>? changes;
    void push() => controller.add([...?storesByUid[uid]]);
    controller = StreamController<List<String>>(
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
  Future<String> claim(String uid, String code, {required DateTime now}) async {
    final normalized = normalizeInviteCode(code);
    if (normalized == null) throw const OwnerException(wrongCodeMessage);
    if (claimFailsOffline) {
      claimFailsOffline = false;
      throw const OwnerException(notLinkedMessage);
    }
    final invite = invites[normalized];
    if (invite == null) throw const OwnerException(wrongCodeMessage);
    if (invite.usedBy == uid) return invite.storeId;
    if (invite.usedBy != null) throw const OwnerException(wrongCodeMessage);
    if (invite.expiresAt.isBefore(now)) {
      throw const OwnerException(expiredCodeMessage);
    }
    invites[normalized] = (
      storeId: invite.storeId,
      expiresAt: invite.expiresAt,
      usedBy: uid,
    );
    final mine = storesByUid.putIfAbsent(uid, () => []);
    if (!mine.contains(invite.storeId)) mine.add(invite.storeId);
    _changes.add(null);
    return invite.storeId;
  }

  @override
  Future<void> setAvailable(
    String storeId,
    String productId,
    bool available,
  ) async {
    _failIfAsked();
    availability['$storeId/$productId'] = available;
  }

  @override
  Future<void> setPaused(String storeId, bool paused) async {
    _failIfAsked();
    this.paused[storeId] = paused;
  }

  @override
  Future<void> saveGcash(
    String storeId, {
    PickedImage? qr,
    required String number,
    required String name,
    required String storeName,
  }) async {
    _failIfAsked();
    if (qr == null && !qrByStore.containsKey(storeId)) {
      throw const OwnerException(chooseQrMessage);
    }
    if (qr != null) qrByStore[storeId] = 'qr-new-${++_nextQr}';
    gcash.add((
      storeId: storeId,
      qr: qr,
      number: number,
      name: name,
      storeName: storeName,
    ));
  }
}
