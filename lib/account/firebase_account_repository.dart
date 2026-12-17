import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import 'account.dart';
import 'account_errors.dart';

/// Accounts on Firebase: sign-in through Firebase Authentication (email and
/// password, with a link emailed to confirm the address),
/// and a private profile per person in Firestore at
/// `users/{uid}` ({name, email, phone, createdAt}), which the security
/// rules let only its owner read or change.
class FirebaseAccountRepository implements AccountRepository {
  FirebaseAccountRepository({FirebaseAuth? auth, FirebaseFirestore? db})
    : _auth = auth ?? FirebaseAuth.instance,
      _db =
          db ??
          FirebaseFirestore.instanceFor(
            app: Firebase.app(),
            databaseId: firestoreDatabaseId,
          );

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  /// The latest profile seen per person, so a fresh event can be built
  /// without waiting on the database.
  final _profiles = <String, Map<String, dynamic>>{};

  /// For changes `userChanges()` doesn't announce (a reload, a saved phone).
  final _changed = StreamController<void>.broadcast();

  /// How long to wait for the server to confirm a profile write. Past
  /// this, the write is kept on the device and syncs when back online.
  static const _writeWait = Duration(seconds: 5);

  DocumentReference<Map<String, dynamic>> _profile(String uid) =>
      _db.collection('users').doc(uid);

  AppUser _toAppUser(User user) {
    final profile = _profiles[user.uid];
    final email = user.email ?? '';
    final savedName = (profile?['name'] as String?)?.trim() ?? '';
    final authName = user.displayName?.trim() ?? '';
    return AppUser(
      uid: user.uid,
      name: savedName.isNotEmpty
          ? savedName
          : authName.isNotEmpty
          ? authName
          : email.split('@').first,
      email: email,
      phone: (profile?['phone'] as String?) ?? '',
      emailVerified: user.emailVerified,
      memberSince: user.metadata.creationTime?.toLocal(),
    );
  }

  User _requireUser() =>
      _auth.currentUser ??
      (throw const AccountException('You are not logged in.'));

  /// Runs [call], turning Firebase failures into [AccountException]s.
  Future<T> _guard<T>(AccountAction action, Future<T> Function() call) async {
    try {
      return await call();
    } on FirebaseException catch (e) {
      debugPrint('Account ${action.name} failed: ${e.plugin}/${e.code}');
      throw accountErrorFor(e.code, action);
    }
  }

  @override
  AppUser? get currentUser {
    final user = _auth.currentUser;
    return user == null ? null : _toAppUser(user);
  }

  @override
  Stream<AppUser?> watchUser() {
    late final StreamController<AppUser?> out;
    StreamSubscription<User?>? authSub;
    StreamSubscription<void>? changedSub;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? profileSub;
    String? following;

    void emit() {
      final user = _auth.currentUser;
      out.add(user == null ? null : _toAppUser(user));
    }

    void follow(User? user) {
      if (user?.uid != following) {
        profileSub?.cancel();
        profileSub = null;
        following = user?.uid;
        if (user != null) {
          // A saved session comes back with the verified flag it had when
          // it was stored, so an email confirmed since then would still show
          // as unconfirmed. Ask Firebase once.
          if (!user.emailVerified) unawaited(refresh());
          profileSub = _profile(user.uid).snapshots().listen((snap) {
            final data = snap.data();
            if (data != null) _profiles[user.uid] = data;
            emit();
          }, onError: (Object e) => debugPrint('Profile unavailable: $e'));
        }
      }
      emit();
    }

    out = StreamController<AppUser?>(
      onListen: () {
        authSub = _auth.userChanges().listen(follow, onError: out.addError);
        changedSub = _changed.stream.listen((_) => emit());
      },
      onCancel: () async {
        await authSub?.cancel();
        await changedSub?.cancel();
        await profileSub?.cancel();
      },
    );
    return out.stream;
  }

  @override
  Future<void> logIn({required String email, required String password}) =>
      _guard(AccountAction.logIn, () async {
        await _auth.signInWithEmailAndPassword(
          email: email.trim(),
          password: password,
        );
      });

  @override
  Future<void> signUp({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) => _guard(AccountAction.signUp, () async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = cred.user!;
    final profile = <String, dynamic>{
      'name': name.trim(),
      'email': user.email,
      'phone': phone.trim(),
    };
    _profiles[user.uid] = profile;
    await user.updateDisplayName(name.trim());
    _changed.add(null);
    // The account exists whatever happens to these two; a failed
    // profile write is redone by the next edit, and the link can be
    // sent again from Home or the Profile.
    unawaited(
      _profile(user.uid)
          .set({...profile, 'createdAt': FieldValue.serverTimestamp()})
          .catchError(
            (Object e) => debugPrint('Saving the new profile failed: $e'),
          ),
    );
    unawaited(
      user.sendEmailVerification().catchError(
        (Object e) => debugPrint('Confirmation email failed: $e'),
      ),
    );
  });

  @override
  Future<void> sendPasswordReset(String email) => _guard(
    AccountAction.resetPassword,
    () => _auth.sendPasswordResetEmail(email: email.trim()),
  );

  @override
  Future<void> sendEmailVerification() => _guard(
    AccountAction.update,
    () => _requireUser().sendEmailVerification(),
  );

  @override
  Future<void> refresh() async {
    final user = _auth.currentUser;
    if (user == null) return;
    try {
      final wasVerified = user.emailVerified;
      await user.reload();
      // The database reads "confirmed" from the sign-in token, which only
      // learns of it when renewed: renew it now, so the first order works.
      final now = _auth.currentUser;
      if (!wasVerified && (now?.emailVerified ?? false)) {
        await now!.getIdToken(true);
      }
    } on FirebaseException catch (e) {
      debugPrint('Refreshing the account failed: ${e.code}');
    }
    _changed.add(null);
  }

  @override
  Future<void> updateDetails({String? name, String? phone}) =>
      _guard(AccountAction.update, () async {
        final user = _requireUser();
        final changes = <String, dynamic>{
          if (name != null) 'name': name.trim(),
          if (phone != null) 'phone': phone.trim(),
          'email': user.email,
        };
        final before = _profiles[user.uid];
        if (name != null) await user.updateDisplayName(name.trim());
        // Show the change at once; put it back if the server refuses it.
        _profiles[user.uid] = {...?before, ...changes};
        _changed.add(null);
        try {
          await _profile(user.uid)
              .set(changes, SetOptions(merge: true))
              .timeout(_writeWait, onTimeout: () {});
        } on FirebaseException {
          if (before == null) {
            _profiles.remove(user.uid);
          } else {
            _profiles[user.uid] = before;
          }
          _changed.add(null);
          rethrow;
        }
      });

  /// Asks for the password again before a sensitive change.
  Future<User> _confirmPassword(String password) async {
    final user = _requireUser();
    await _guard(
      AccountAction.reauthenticate,
      () => user.reauthenticateWithCredential(
        EmailAuthProvider.credential(
          email: user.email ?? '',
          password: password,
        ),
      ),
    );
    return user;
  }

  @override
  Future<void> changePassword({
    required String current,
    required String next,
  }) async {
    final user = await _confirmPassword(current);
    await _guard(AccountAction.update, () => user.updatePassword(next));
  }

  @override
  Future<void> deleteAccount({required String password}) async {
    final user = await _confirmPassword(password);
    await _guard(AccountAction.update, () async {
      await _profile(user.uid).delete().timeout(_writeWait, onTimeout: () {});
      _profiles.remove(user.uid);
      await user.delete();
    });
  }

  @override
  Future<void> logOut() => _auth.signOut();
}
