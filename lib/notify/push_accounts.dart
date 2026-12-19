import 'package:flutter/foundation.dart';

import '../account/account.dart';
import 'push_service.dart';

/// Accounts that stop this device being notified for the account before it
/// goes: logging out or deleting it unregisters first (the server needs the
/// person still signed in to accept that). A failed unregister never stops
/// the log out. Everything else is [inner].
class PushAwareAccounts implements AccountRepository {
  PushAwareAccounts(this.inner, this.push);

  final AccountRepository inner;
  final PushService push;

  Future<void> _unregister() async {
    try {
      await push.unregister();
    } on Object catch (e) {
      debugPrint('Device not unregistered: $e');
    }
  }

  Future<void> _resume() async {
    try {
      await push.resume();
    } on Object catch (e) {
      debugPrint('Device not registered again: $e');
    }
  }

  @override
  Future<void> logOut() async {
    await _unregister();
    await inner.logOut();
  }

  @override
  Future<void> deleteAccount({required String password}) async {
    await _unregister();
    try {
      await inner.deleteAccount(password: password);
    } on Object {
      // Still signed in (the password was wrong): notify this phone again.
      await _resume();
      rethrow;
    }
  }

  @override
  Stream<AppUser?> watchUser() => inner.watchUser();

  @override
  AppUser? get currentUser => inner.currentUser;

  @override
  Future<void> logIn({required String email, required String password}) =>
      inner.logIn(email: email, password: password);

  @override
  Future<void> signUp({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) =>
      inner.signUp(name: name, email: email, phone: phone, password: password);

  @override
  Future<void> sendPasswordReset(String email) =>
      inner.sendPasswordReset(email);

  @override
  Future<void> sendEmailVerification() => inner.sendEmailVerification();

  @override
  Future<void> refresh() => inner.refresh();

  @override
  Future<void> updateDetails({String? name, String? phone}) =>
      inner.updateDetails(name: name, phone: phone);

  @override
  Future<void> changePassword({
    required String current,
    required String next,
  }) => inner.changePassword(current: current, next: next);
}
