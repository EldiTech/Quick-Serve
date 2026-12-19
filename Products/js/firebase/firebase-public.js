// The project's public web settings: the same web config the app uses
// (lib/firebase_options.dart). These values identify the project; they are
// not secrets. What protects the data is firestore.rules. The landing page and
// the sign-up page load only this file, never firebase-config.js.
export const firebaseConfig = {
  apiKey: 'AIzaSyCuSoBUFYukr0SxObVPO6RB7jZSdW4jGR8',
  appId: '1:189482894002:web:5e1d9c857f2b377d803fab',
  messagingSenderId: '189482894002',
  projectId: 'quick-serve-7ec9c',
  authDomain: 'quick-serve-7ec9c.firebaseapp.com',
  storageBucket: 'quick-serve-7ec9c.firebasestorage.app',
};

// The project's Firestore database is named "default" (not "(default)").
export const databaseId = 'default';

// Web push (order notifications). Both are public, like the settings above.
// vapidKey is the "Web Push certificate" public key from Firebase console >
// Project settings > Cloud Messaging; it stays empty until that is generated,
// and while it is empty the "Turn on notifications" button stays hidden.
// firebase-messaging-sw.js repeats firebaseConfig above (a service worker
// can't import this file); a test keeps the two the same.
export const vapidKey = '';

// The Vercel project that sends the notifications (server/). Empty until the
// first deploy: set it to the address Vercel prints then. While it is empty
// nothing is sent (no sign-in token goes to an address nobody here owns) and
// the "Turn on notifications" button stays hidden.
export const notifyServer = '';
