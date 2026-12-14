import 'dart:async';
import 'dart:io' show SocketException;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import '../device/device_services.dart';
import '../firebase_options.dart';
import '../order/order_repository.dart' show notSavedMessage;

const wrongCodeMessage = "That code didn't work. Ask QuickServe for a new one.";
const expiredCodeMessage =
    'That code has expired. Ask QuickServe for a new one.';
const notLinkedMessage = 'Not linked. Check your connection and try again.';
const chooseQrMessage = 'Choose your GCash QR picture';

/// Why an owner's change didn't go through, worded for them.
class OwnerException implements Exception {
  const OwnerException(this.message);

  final String message;

  @override
  String toString() => 'OwnerException($message)';
}

/// An invite code as QuickServe made it: [text] in capitals, without
/// spaces or dashes; null when it can't be one (8 characters from
/// ABCDEFGHJKLMNPQRSTUVWXYZ23456789).
String? normalizeInviteCode(String text) {
  final code = text.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  return RegExp(r'^[A-HJ-NP-Z2-9]{8}$').hasMatch(code) ? code : null;
}

/// What a store owner does in the app: link their store, switch items sold
/// out, pause orders and set up GCash.
abstract interface class OwnerRepository {
  /// The ids of the stores [uid] owns, live.
  Stream<List<String>> watchMyStores(String uid);

  /// Links [uid] to the store an invite [code] is for, and returns its id.
  /// Fails with an [OwnerException].
  Future<String> claim(String uid, String code, {required DateTime now});

  /// Switches a menu item available or sold out.
  Future<void> setAvailable(String storeId, String productId, bool available);

  /// Turns new orders away, or takes them again.
  Future<void> setPaused(String storeId, bool paused);

  /// Saves the store's GCash details. Without a new [qr] the current QR
  /// picture stays; with none yet, fails with [chooseQrMessage].
  Future<void> saveGcash(
    String storeId, {
    PickedImage? qr,
    required String number,
    required String name,
    required String storeName,
  });
}

enum _Claim { linked, wrong, expired }

/// Owners in Firestore: `members/{storeId}_{uid}`, claimed with
/// `invites/{code}`.
class FirestoreOwnerRepository implements OwnerRepository {
  FirestoreOwnerRepository([FirebaseFirestore? db])
    : _db =
          db ??
          FirebaseFirestore.instanceFor(
            app: Firebase.app(),
            databaseId: firestoreDatabaseId,
          );

  final FirebaseFirestore _db;

  static const timeout = Duration(seconds: 15);

  @override
  Stream<List<String>> watchMyStores(String uid) => _db
      .collection('members')
      .where('uid', isEqualTo: uid)
      .snapshots()
      .map(
        (snap) => [
          for (final d in snap.docs)
            if (d.data()['storeId'] case final String storeId) storeId,
        ]..sort(),
      );

  @override
  Future<String> claim(String uid, String code, {required DateTime now}) async {
    final normalized = normalizeInviteCode(code);
    if (normalized == null) throw const OwnerException(wrongCodeMessage);
    final invite = _db.collection('invites').doc(normalized);
    final (_Claim, String) outcome;
    try {
      // Read the invite, then create the membership and mark the invite
      // used, together: what the rules' claim expects.
      outcome = await _db
          .runTransaction<(_Claim, String)>((tx) async {
            final snap = await tx.get(invite);
            final data = snap.data();
            if (!snap.exists || data == null) return (_Claim.wrong, '');
            final storeId = data['storeId'];
            if (storeId is! String) return (_Claim.wrong, '');
            final usedBy = data['usedBy'];
            if (usedBy == uid) return (_Claim.linked, storeId);
            if (usedBy != null) return (_Claim.wrong, '');
            final expiresAt = data['expiresAt'];
            if (expiresAt is! Timestamp || expiresAt.toDate().isBefore(now)) {
              return (_Claim.expired, '');
            }
            tx.set(_db.collection('members').doc('${storeId}_$uid'), {
              'storeId': storeId,
              'uid': uid,
              'role': 'owner',
              'inviteCode': normalized,
              'createdAt': FieldValue.serverTimestamp(),
            });
            tx.update(invite, {
              'usedBy': uid,
              'usedAt': FieldValue.serverTimestamp(),
            });
            return (_Claim.linked, storeId);
          })
          .timeout(timeout);
    } on FirebaseException catch (e) {
      debugPrint('Store not linked: ${e.code} ${e.message}');
      throw OwnerException(
        e.code == 'permission-denied' ? wrongCodeMessage : notLinkedMessage,
      );
    } on TimeoutException {
      throw const OwnerException(notLinkedMessage);
    } on SocketException {
      throw const OwnerException(notLinkedMessage);
    }
    return switch (outcome) {
      (_Claim.linked, final storeId) => storeId,
      (_Claim.wrong, _) => throw const OwnerException(wrongCodeMessage),
      (_Claim.expired, _) => throw const OwnerException(expiredCodeMessage),
    };
  }

  /// Runs [write] in a transaction with the time limit; any failure is
  /// [notSavedMessage], and an [OwnerException] it returns is thrown.
  Future<void> _save(
    Future<OwnerException?> Function(Transaction tx) write,
  ) async {
    final OwnerException? refused;
    try {
      refused = await _db
          .runTransaction<OwnerException?>(write)
          .timeout(timeout);
    } on FirebaseException catch (e) {
      debugPrint('Store change not saved: ${e.code} ${e.message}');
      throw const OwnerException(notSavedMessage);
    } on TimeoutException {
      throw const OwnerException(notSavedMessage);
    } on SocketException {
      throw const OwnerException(notSavedMessage);
    }
    if (refused != null) throw refused;
  }

  DocumentReference<Map<String, dynamic>> _store(String storeId) =>
      _db.collection('stores').doc(storeId);

  @override
  Future<void> setAvailable(String storeId, String productId, bool available) =>
      _save((tx) async {
        final item = _store(storeId).collection('menu').doc(productId);
        final snap = await tx.get(item);
        if (!snap.exists) return const OwnerException(notSavedMessage);
        tx.update(item, {
          'available': available,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return null;
      });

  @override
  Future<void> setPaused(String storeId, bool paused) => _save((tx) async {
    final store = _store(storeId);
    final snap = await tx.get(store);
    if (!snap.exists) return const OwnerException(notSavedMessage);
    tx.update(store, {
      'paused': paused,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return null;
  });

  @override
  Future<void> saveGcash(
    String storeId, {
    PickedImage? qr,
    required String number,
    required String name,
    required String storeName,
  }) => _save((tx) async {
    final store = _store(storeId);
    final snap = await tx.get(store);
    final data = snap.data();
    if (!snap.exists || data == null) {
      return const OwnerException(notSavedMessage);
    }
    final current = data['gcash'];
    final currentQr = current is Map && current['qr'] is Map
        ? Map<String, Object?>.from(current['qr'] as Map)
        : null;
    final Map<String, Object?> qrRef;
    if (qr != null) {
      final picture = store.collection('images').doc();
      final alt = 'GCash QR for $storeName';
      tx.set(picture, {
        'data': Blob(qr.jpeg),
        'type': 'image/jpeg',
        'w': qr.width,
        'h': qr.height,
        'alt': alt,
        'createdAt': FieldValue.serverTimestamp(),
      });
      qrRef = {'id': picture.id, 'w': qr.width, 'h': qr.height, 'alt': alt};
      if (currentQr?['id'] case final String oldId when oldId.isNotEmpty) {
        tx.delete(store.collection('images').doc(oldId));
      }
    } else {
      if (currentQr == null || currentQr['id'] is! String) {
        return const OwnerException(chooseQrMessage);
      }
      qrRef = currentQr;
    }
    tx.update(store, {
      'gcash': {'qr': qrRef, 'number': number, 'name': name},
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return null;
  });
}

/// Used where Firebase isn't set up: nobody owns a store.
class UnavailableOwnerRepository implements OwnerRepository {
  const UnavailableOwnerRepository();

  @override
  Stream<List<String>> watchMyStores(String uid) => Stream.value(const []);

  @override
  Future<String> claim(
    String uid,
    String code, {
    required DateTime now,
  }) async => throw const OwnerException(notLinkedMessage);

  @override
  Future<void> setAvailable(
    String storeId,
    String productId,
    bool available,
  ) async => throw const OwnerException(notSavedMessage);

  @override
  Future<void> setPaused(String storeId, bool paused) async =>
      throw const OwnerException(notSavedMessage);

  @override
  Future<void> saveGcash(
    String storeId, {
    PickedImage? qr,
    required String number,
    required String name,
    required String storeName,
  }) async => throw const OwnerException(notSavedMessage);
}

/// Hands an [OwnerRepository] down the tree; without one above it,
/// [OwnerScope.of] gives [UnavailableOwnerRepository].
class OwnerScope extends InheritedWidget {
  const OwnerScope({super.key, required this.repository, required super.child});

  final OwnerRepository repository;

  static OwnerRepository of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<OwnerScope>()?.repository ??
      const UnavailableOwnerRepository();

  @override
  bool updateShouldNotify(OwnerScope oldWidget) =>
      repository != oldWidget.repository;
}
