import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        return macos;
      case TargetPlatform.windows:
      case TargetPlatform.linux:
      default:
        return web; // Fallback for unsupported platforms in testing/desktop
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyAZ4Tfqt7G1wtnG-g2OvIfRvDQS-e8-zB4',
    appId: '1:363988929303:web:637a9889d3383d60854552',
    messagingSenderId: '363988929303',
    projectId: 'fresh-alert-290f4',
    authDomain: 'fresh-alert-290f4.firebaseapp.com',
    storageBucket: 'fresh-alert-290f4.appspot.com',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAZ4Tfqt7G1wtnG-g2OvIfRvDQS-e8-zB4',
    appId: '1:363988929303:android:freshalertandroid',
    messagingSenderId: '363988929303',
    projectId: 'fresh-alert-290f4',
    storageBucket: 'fresh-alert-290f4.appspot.com',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyAZ4Tfqt7G1wtnG-g2OvIfRvDQS-e8-zB4',
    appId: '1:363988929303:ios:freshalertios',
    messagingSenderId: '363988929303',
    projectId: 'fresh-alert-290f4',
    storageBucket: 'fresh-alert-290f4.appspot.com',
    iosBundleId: 'com.example.flutterApplication1',
  );

  static const FirebaseOptions macos = FirebaseOptions(
    apiKey: 'AIzaSyAZ4Tfqt7G1wtnG-g2OvIfRvDQS-e8-zB4',
    appId: '1:363988929303:ios:freshalertios',
    messagingSenderId: '363988929303',
    projectId: 'fresh-alert-290f4',
    storageBucket: 'fresh-alert-290f4.appspot.com',
    iosBundleId: 'com.example.flutterApplication1',
  );
}
