import 'package:flutter_test/flutter_test.dart';
import 'package:quickserve/account/account.dart';
import 'package:quickserve/account/account_errors.dart';

void main() {
  group('AppUser', () {
    AppUser named(String name, {String uid = 'abc123xyz'}) =>
        AppUser(uid: uid, name: name, email: 'x@example.com');

    test('first name skips surrounding and repeated spaces', () {
      expect(named('  Ana   Santos ').firstName, 'Ana');
    });

    test('initials take the first and the last name', () {
      expect(named('Juan dela Cruz').initials, 'JC');
      expect(named('ana').initials, 'A');
      expect(named('   ').initials, '?');
    });

    test('member number is the start of the id, upper-cased', () {
      expect(named('Ana', uid: 'abc123xyz').memberNumber, 'QS-ABC123');
      expect(named('Ana', uid: 'ab').memberNumber, 'QS-AB');
    });
  });

  group('Firebase error codes become messages on the right field', () {
    // (code, action) -> the field the message belongs on; null = whole form.
    final cases = <(String, AccountAction, AccountField?)>[
      ('email-already-in-use', AccountAction.signUp, AccountField.email),
      ('invalid-email', AccountAction.logIn, AccountField.email),
      ('weak-password', AccountAction.signUp, AccountField.password),
      ('invalid-credential', AccountAction.logIn, null),
      ('wrong-password', AccountAction.logIn, null),
      (
        'wrong-password',
        AccountAction.reauthenticate,
        AccountField.currentPassword,
      ),
      (
        'invalid-credential',
        AccountAction.reauthenticate,
        AccountField.currentPassword,
      ),
      ('network-request-failed', AccountAction.signUp, null),
      ('too-many-requests', AccountAction.logIn, null),
    ];
    for (final (code, action, field) in cases) {
      test('$code while ${action.name}', () {
        final e = accountErrorFor(code, action);
        expect(e.field, field);
        expect(e.message, isNotEmpty);
      });
    }

    test('a failed log in never says which half was wrong', () {
      // Saying "no such user" would tell strangers who has an account.
      expect(
        accountErrorFor('user-not-found', AccountAction.logIn).message,
        accountErrorFor('wrong-password', AccountAction.logIn).message,
      );
    });

    test('being offline says so', () {
      expect(
        accountErrorFor('network-request-failed', AccountAction.logIn).message,
        contains('connection'),
      );
    });

    test('an unknown code still gives a usable message', () {
      final e = accountErrorFor('some-new-code', AccountAction.logIn);
      expect(e.field, isNull);
      expect(e.message, contains('Try again'));
    });
  });
}
