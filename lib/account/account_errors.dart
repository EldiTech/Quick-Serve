import 'account.dart';

/// What the person was doing when an account call failed; the same code
/// can mean different things (a wrong password at log in is a form-level
/// message, while confirming who you are it belongs on the password field).
enum AccountAction { logIn, signUp, resetPassword, reauthenticate, update }

/// Turns a Firebase Auth error code into words for the person using the
/// app, placed on the field it concerns.
AccountException accountErrorFor(String code, AccountAction action) {
  switch (code) {
    case 'invalid-email':
    case 'missing-email':
      return const AccountException(
        "That email address doesn't look right.",
        field: AccountField.email,
      );
    case 'email-already-in-use':
      return const AccountException(
        'There is already an account with this email. Log in instead?',
        field: AccountField.email,
      );
    case 'weak-password':
      return const AccountException(
        'Choose a stronger password: at least 8 characters.',
        field: AccountField.password,
      );
    // One message for every wrong-credentials code, so a failed log in
    // never reveals whether an account exists for that email.
    case 'wrong-password':
    case 'invalid-credential':
    case 'invalid-login-credentials':
    case 'INVALID_LOGIN_CREDENTIALS':
    case 'user-not-found':
    case 'user-mismatch':
      if (action == AccountAction.reauthenticate) {
        return const AccountException(
          "That password isn't right.",
          field: AccountField.currentPassword,
        );
      }
      return const AccountException(
        "That email and password don't match. Try again, or reset your password.",
      );
    case 'user-disabled':
      return const AccountException('This account has been turned off.');
    case 'too-many-requests':
      return const AccountException(
        'Too many tries in a row. Wait a minute, then try again.',
      );
    case 'network-request-failed':
    case 'unavailable':
      return const AccountException(
        "You're offline. Check your connection and try again.",
      );
    case 'requires-recent-login':
      return const AccountException(
        'For your security, log out and back in, then try again.',
      );
    case 'operation-not-allowed':
      return const AccountException(
        "Email sign-in isn't switched on for QuickServe yet.",
      );
    default:
      return const AccountException('Something went wrong. Try again.');
  }
}
