import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// A signed-in QuickServe customer.
@immutable
class AppUser {
  const AppUser({
    required this.uid,
    required this.name,
    required this.email,
    this.phone = '',
    this.emailVerified = false,
    this.memberSince,
  });

  final String uid;
  final String name;
  final String email;

  /// Empty when they haven't added one.
  final String phone;
  final bool emailVerified;

  /// When the account was created, if known.
  final DateTime? memberSince;

  List<String> get _names =>
      name.trim().split(RegExp(r'\s+'))..removeWhere((n) => n.isEmpty);

  String get firstName => _names.isEmpty ? '' : _names.first;

  /// First and last initial, for avatars.
  String get initials {
    final names = _names;
    if (names.isEmpty) return '?';
    final first = names.first.characters.first;
    if (names.length == 1) return first.toUpperCase();
    return (first + names.last.characters.first).toUpperCase();
  }

  /// A short, stable reference printed on the member ticket.
  String get memberNumber =>
      'QS-${uid.substring(0, uid.length < 6 ? uid.length : 6).toUpperCase()}';

  AppUser copyWith({String? name, String? phone, bool? emailVerified}) =>
      AppUser(
        uid: uid,
        name: name ?? this.name,
        email: email,
        phone: phone ?? this.phone,
        emailVerified: emailVerified ?? this.emailVerified,
        memberSince: memberSince,
      );

  @override
  bool operator ==(Object other) =>
      other is AppUser &&
      other.uid == uid &&
      other.name == name &&
      other.email == email &&
      other.phone == phone &&
      other.emailVerified == emailVerified &&
      other.memberSince == memberSince;

  @override
  int get hashCode =>
      Object.hash(uid, name, email, phone, emailVerified, memberSince);
}

/// The form field a failure belongs on.
enum AccountField { name, email, phone, password, currentPassword }

/// Why an account action failed, worded for the person using the app.
class AccountException implements Exception {
  const AccountException(this.message, {this.field});

  final String message;

  /// Where to show [message]; null means above the whole form.
  final AccountField? field;

  @override
  String toString() => 'AccountException($message)';
}

/// Everything the app can do with accounts. Every method fails with an
/// [AccountException].
abstract interface class AccountRepository {
  /// The signed-in person, or null; re-emitted whenever that changes.
  Stream<AppUser?> watchUser();

  AppUser? get currentUser;

  Future<void> logIn({required String email, required String password});

  /// Creates the account, signs in to it and emails a link to confirm the
  /// address. The account works straight away; the app reminds them to
  /// confirm until they do.
  Future<void> signUp({
    required String name,
    required String email,
    required String phone,
    required String password,
  });

  Future<void> sendPasswordReset(String email);

  /// Sends a link that confirms the signed-in person owns their email.
  Future<void> sendEmailVerification();

  /// Picks up changes made elsewhere, such as a confirmed email.
  Future<void> refresh();

  /// Changes the fields given; an empty [phone] removes it.
  Future<void> updateDetails({String? name, String? phone});

  Future<void> changePassword({required String current, required String next});

  /// Deletes the account and everything saved with it.
  Future<void> deleteAccount({required String password});

  Future<void> logOut();
}

/// Used where Firebase isn't set up: nobody is signed in and nobody can be.
class UnavailableAccountRepository implements AccountRepository {
  const UnavailableAccountRepository();

  static const _unavailable = AccountException(
    "Accounts aren't available on this device yet.",
  );

  @override
  Stream<AppUser?> watchUser() => Stream.value(null);

  @override
  AppUser? get currentUser => null;

  @override
  Future<void> logIn({required String email, required String password}) =>
      Future.error(_unavailable);

  @override
  Future<void> signUp({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) => Future.error(_unavailable);

  @override
  Future<void> sendPasswordReset(String email) => Future.error(_unavailable);

  @override
  Future<void> sendEmailVerification() => Future.error(_unavailable);

  @override
  Future<void> refresh() async {}

  @override
  Future<void> updateDetails({String? name, String? phone}) =>
      Future.error(_unavailable);

  @override
  Future<void> changePassword({
    required String current,
    required String next,
  }) => Future.error(_unavailable);

  @override
  Future<void> deleteAccount({required String password}) =>
      Future.error(_unavailable);

  @override
  Future<void> logOut() async {}
}

/// Hands the [AccountRepository] and the signed-in person down the tree,
/// and rebuilds what depends on them when someone logs in or out.
class AccountScope extends StatefulWidget {
  const AccountScope({
    super.key,
    required this.repository,
    required this.child,
  });

  final AccountRepository repository;
  final Widget child;

  /// Without a scope above (tests, previews), accounts are unavailable.
  static AccountRepository repositoryOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_AccountInherited>()
          ?.repository ??
      const UnavailableAccountRepository();

  /// The signed-in person, or null for a guest.
  static AppUser? userOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_AccountInherited>()?.user;

  @override
  State<AccountScope> createState() => _AccountScopeState();
}

class _AccountScopeState extends State<AccountScope> {
  StreamSubscription<AppUser?>? _subscription;
  AppUser? _user;

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Back from the inbox after confirming the email: pick that up, whichever
    // screen is showing.
    _lifecycle = AppLifecycleListener(
      onResume: () => widget.repository.refresh(),
    );
    _listen();
  }

  @override
  void didUpdateWidget(AccountScope old) {
    super.didUpdateWidget(old);
    if (old.repository != widget.repository) _listen();
  }

  void _listen() {
    _subscription?.cancel();
    _user = widget.repository.currentUser;
    _subscription = widget.repository.watchUser().listen((user) {
      if (mounted && user != _user) setState(() => _user = user);
    }, onError: (Object e) => debugPrint('Account state unavailable: $e'));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _AccountInherited(
    repository: widget.repository,
    user: _user,
    child: widget.child,
  );
}

class _AccountInherited extends InheritedWidget {
  const _AccountInherited({
    required this.repository,
    required this.user,
    required super.child,
  });

  final AccountRepository repository;
  final AppUser? user;

  @override
  bool updateShouldNotify(_AccountInherited old) =>
      repository != old.repository || user != old.user;
}
