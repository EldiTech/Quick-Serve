// Firebase settings for project quick-serve-7ec9c, in the shape
// `flutterfire configure` writes. Android comes from google-services.json;
// web (and Windows, which runs on the web app's settings) from the web app
// registered in the Firebase console.
//
// These keys identify the project; they are not secrets. Access is guarded
// by firestore.rules, not by hiding them.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.windows:
        return windows;
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        throw UnsupportedError(
          'Firebase is not set up for Apple platforms yet: register an iOS '
          'app in the Firebase console, then add its options here.',
        );
      default:
        throw UnsupportedError(
          'Firebase is not set up for $defaultTargetPlatform.',
        );
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBLrXFbECMZAfIbRU6TPkDsoLxawDy1HPE',
    appId: '1:189482894002:android:b47c930237ee209f803fab', // com.quickserve.quickserve
    messagingSenderId: '189482894002',
    projectId: 'quick-serve-7ec9c',
    storageBucket: 'quick-serve-7ec9c.firebasestorage.app',
  );

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCuSoBUFYukr0SxObVPO6RB7jZSdW4jGR8',
    appId: '1:189482894002:web:5e1d9c857f2b377d803fab',
    messagingSenderId: '189482894002',
    projectId: 'quick-serve-7ec9c',
    authDomain: 'quick-serve-7ec9c.firebaseapp.com',
    storageBucket: 'quick-serve-7ec9c.firebasestorage.app',
    measurementId: 'G-5VSXR1XF0S',
  );

  static const FirebaseOptions windows = web;
}

/// The project's Firestore database. It was created with the ID `default`,
/// which is a named database, not Firebase's built-in `(default)`; the
/// plain `FirebaseFirestore.instance` would look for the latter and fail.
const firestoreDatabaseId = 'default';
