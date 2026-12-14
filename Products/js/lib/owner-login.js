// Which Firebase account the store manager's sign-in should use.
//
// Only QuickServe staff get in: an account with a document in the `admins`
// collection, which no page can write. Two ways to type it:
//   - a staff username (`quickserve2026`), which is the account
//     `quickserve2026@quickserve.local`, or
//   - the account's email.
// Either way Firebase checks the password that was typed; the page stores
// no password of its own.

/** Same email check as the app (lib/auth/validators.dart). */
export const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

/** Staff usernames are accounts at this made-up domain. */
export const STAFF_DOMAIN = 'quickserve.local';

const USERNAME = /^[a-z0-9][a-z0-9._-]{0,63}$/i;

/**
 * @param {string} identifier  what was typed as "Email or username"
 * @returns {{kind: 'username' | 'email', email: string} | null}  null when it is neither
 */
export function loginAccount(identifier) {
  const id = String(identifier ?? '').trim();
  if (EMAIL.test(id)) return { kind: 'email', email: id };
  if (USERNAME.test(id)) return { kind: 'username', email: `${id.toLowerCase()}@${STAFF_DOMAIN}` };
  return null;
}
