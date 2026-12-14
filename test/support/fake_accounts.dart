import 'dart:async';

import 'package:quickserve/account/account.dart';

/// In-memory stand-in for Firebase accounts that keeps the same contract:
/// the same failures (as [AccountException]s with the same fields) and the
/// same stream of the signed-in user.
class FakeAccountRepository implements AccountRepository {
  FakeAccountRepository();

  /// Starts signed in, as a person who already has an account.
  factory FakeAccountRepository.signedIn({
    String name = 'Ana Santos',
    String email = 'ana@example.com',
    String password = 'secret-pass',
    String phone = '',
    bool verified = true,
  }) {
    final repo = FakeAccountRepository()
      ..addAccount(
        name: name,
        email: email,
        password: password,
        phone: phone,
        verified: verified,
      );
    repo._current = repo._accounts[_key(email)]!.user;
    return repo;
  }

  final _accounts = <String, _Account>{};
  final _changes = StreamController<AppUser?>.broadcast();
  AppUser? _current;
  var _nextUid = 1;

  /// Addresses a password-reset link was sent to, in order.
  final resetLinksSentTo = <String>[];

  /// How many email-confirmation links were sent.
  var verificationLinksSent = 0;

  static String _key(String email) => email.trim().toLowerCase();

  bool hasAccount(String email) => _accounts.containsKey(_key(email));

  String passwordOf(String email) => _accounts[_key(email)]!.password;

  void addAccount({
    required String name,
    required String email,
    required String password,
    String phone = '',
    bool verified = true,
  }) {
    _accounts[_key(email)] = _Account(
      password,
      AppUser(
        uid: 'user${_nextUid++}abc',
        name: name,
        email: email,
        phone: phone,
        emailVerified: verified,
        memberSince: DateTime(2026, 12, 7),
      ),
    );
  }

  void _set(AppUser? user) {
    _current = user;
    if (user != null) _accounts[_key(user.email)]?.user = user;
    _changes.add(user);
  }

  AppUser _requireUser() {
    final user = _current;
    if (user == null) throw const AccountException('You are not logged in.');
    return user;
  }

  void _checkPassword(String password) {
    if (_accounts[_key(_requireUser().email)]!.password != password) {
      throw const AccountException(
        "That password isn't right.",
        field: AccountField.currentPassword,
      );
    }
  }

  @override
  AppUser? get currentUser => _current;

  @override
  Stream<AppUser?> watchUser() async* {
    yield _current;
    yield* _changes.stream;
  }

  @override
  Future<void> logIn({required String email, required String password}) async {
    final account = _accounts[_key(email)];
    if (account == null || account.password != password) {
      throw const AccountException(
        "That email and password don't match. Try again, or reset your password.",
      );
    }
    _set(account.user);
  }

  @override
  Future<void> signUp({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) async {
    if (hasAccount(email)) {
      throw const AccountException(
        'There is already an account with this email. Log in instead?',
        field: AccountField.email,
      );
    }
    addAccount(
      name: name.trim(),
      email: email.trim(),
      password: password,
      phone: phone.trim(),
      verified: false,
    );
    _set(_accounts[_key(email)]!.user);
    verificationLinksSent++;
    // Signed in, with the rest still on its way (as Firebase can be).
    await signUpHold?.future;
  }

  /// Set to keep [signUp] from finishing until it completes.
  Completer<void>? signUpHold;

  @override
  Future<void> sendPasswordReset(String email) async =>
      resetLinksSentTo.add(email);

  @override
  Future<void> sendEmailVerification() async {
    _requireUser();
    verificationLinksSent++;
  }

  /// Confirms the email on the "server" only, as when the link is opened in
  /// another window: the signed-in app keeps its old copy until [refresh].
  void confirmEmailElsewhere(String email) {
    final account = _accounts[_key(email)]!;
    account.user = account.user.copyWith(emailVerified: true);
  }

  @override
  Future<void> refresh() async {
    final user = _current;
    if (user != null) _set(_accounts[_key(user.email)]?.user ?? user);
  }

  @override
  Future<void> updateDetails({String? name, String? phone}) async {
    final user = _requireUser();
    _set(user.copyWith(name: name, phone: phone));
  }

  @override
  Future<void> changePassword({
    required String current,
    required String next,
  }) async {
    _checkPassword(current);
    _accounts[_key(_requireUser().email)]!.password = next;
  }

  @override
  Future<void> deleteAccount({required String password}) async {
    _checkPassword(password);
    _accounts.remove(_key(_requireUser().email));
    _set(null);
  }

  @override
  Future<void> logOut() async => _set(null);
}

class _Account {
  _Account(this.password, this.user);
  String password;
  AppUser user;
}
