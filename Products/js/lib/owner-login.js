// What the store manager's sign-in should do with what was typed.
//
// Only store owners get in. An owner is a Firebase account with a document in
// the `admins` collection, which no page can write. Two ways to sign in:
//   - the owner username from firebase-config.js (`admin`), which signs in to
//     the admin Firebase account behind the scenes, or
//   - an email and password, checked by Firebase; the page then checks the
//     `admins` document and signs out anyone who isn't an owner.

/** Same email check as the app (lib/auth/validators.dart). */
export const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

/**
 * @param {string} identifier  what was typed as "Email or username"
 * @param {string} password
 * @param {{username: string, password: string}} gate  the owner username and its password
 * @returns {'gate' | 'gate-wrong' | 'email' | 'unknown'}
 */
export function classifyLogin(identifier, password, gate) {
  const id = String(identifier ?? '').trim();
  if (id && id.toLowerCase() === String(gate.username).toLowerCase()) {
    return password === gate.password ? 'gate' : 'gate-wrong';
  }
  if (EMAIL.test(id)) return 'email';
  return 'unknown';
}
