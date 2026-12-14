// Firebase Authentication error codes in words, and the field they belong to.
// Mirrors the app's lib/account/account_errors.dart so the website and the
// app say the same thing.

const OFFLINE = "You're offline. Check your connection and try again.";

/**
 * @param {string} code  a Firebase error code, with or without "auth/"
 * @param {'logIn' | 'signUp'} action  what the person was doing
 * @returns {{message: string, field: 'email' | 'password' | null}}
 */
export function accountMessage(code, action) {
  switch (String(code ?? '').replace(/^auth\//, '')) {
    case 'invalid-email':
    case 'missing-email':
      return { message: "That email address doesn't look right.", field: 'email' };
    case 'email-already-in-use':
      return { message: 'There is already an account with this email.', field: 'email' };
    case 'weak-password':
      return { message: 'Choose a stronger password: at least 8 characters.', field: 'password' };
    // One message for every wrong-credentials code, so a failed sign-in never
    // reveals whether an account exists for that email.
    case 'wrong-password':
    case 'invalid-credential':
    case 'invalid-login-credentials':
    case 'INVALID_LOGIN_CREDENTIALS':
    case 'user-not-found':
    case 'user-mismatch':
      return { message: "That email and password don't match.", field: null };
    case 'user-disabled':
      return { message: 'This account has been turned off.', field: null };
    case 'too-many-requests':
      return { message: 'Too many tries in a row. Wait a minute, then try again.', field: null };
    case 'network-request-failed':
    case 'unavailable':
    case 'timeout':
      return { message: OFFLINE, field: null };
    case 'operation-not-allowed':
      return {
        message: action === 'signUp'
          ? "Creating accounts isn't switched on for QuickServe yet."
          : "Email sign-in isn't switched on for QuickServe yet.",
        field: null,
      };
    default:
      return { message: 'Something went wrong. Try again.', field: null };
  }
}
