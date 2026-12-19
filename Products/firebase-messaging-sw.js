// Order notifications when the /store page is closed. Firebase shows the
// notification itself (the server sends a "notification" message); this file
// only starts Firebase messaging and handles the click.
//
// A service worker can't import ES modules, so the public settings from
// js/firebase/firebase-public.js are repeated here. They are not secrets, and
// Products/test/push.test.mjs fails if the two ever differ.
importScripts('https://www.gstatic.com/firebasejs/11.10.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/11.10.0/firebase-messaging-compat.js');

// Tapping a notification: show the open /store tab and tell it which order,
// or open the notification's link in a new tab. This is added before
// Firebase's own click handler (which would open a second tab) and stops it.
self.addEventListener('notificationclick', (event) => {
  event.stopImmediatePropagation();
  event.notification.close();
  const data = event.notification.data || {};
  const fcm = data.FCM_MSG || {};
  const orderId = (fcm.data && fcm.data.orderId) || data.orderId || null;
  const link = (fcm.notification && fcm.notification.click_action) || data.link
    || (fcm.fcmOptions && fcm.fcmOptions.link) || data.url || null;
  event.waitUntil((async () => {
    const tabs = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const store = tabs.find((t) => new URL(t.url).pathname.replace(/\/$/, '') === '/store');
    if (store && orderId) {
      await store.focus();
      store.postMessage({ orderId });
      return;
    }
    if (link) await self.clients.openWindow(link);
    else if (orderId) await self.clients.openWindow('/store?order=' + encodeURIComponent(orderId));
  })());
});

firebase.initializeApp({
  apiKey: 'AIzaSyCuSoBUFYukr0SxObVPO6RB7jZSdW4jGR8',
  appId: '1:189482894002:web:5e1d9c857f2b377d803fab',
  messagingSenderId: '189482894002',
  projectId: 'quick-serve-7ec9c',
  authDomain: 'quick-serve-7ec9c.firebaseapp.com',
  storageBucket: 'quick-serve-7ec9c.firebasestorage.app',
});
firebase.messaging();
