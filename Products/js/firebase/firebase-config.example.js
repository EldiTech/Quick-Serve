// Copy this file to firebase-config.js (which git ignores) and fill it in.
// The public settings live in firebase-public.js; this file adds the store
// manager's owner sign-in, and only the store manager loads it.
// Keep the real file private: anyone with it can edit the app's stores.
export { firebaseConfig, databaseId } from './firebase-public.js';

// The page's own gate in front of the manager.
export const localLogin = { username: 'admin', password: 'change-me' };

// A QuickServe admin account (a document in the admins collection).
export const firebaseAccount = {
  email: 'admin@example.com',
  password: 'change-me-to-something-long',
};
