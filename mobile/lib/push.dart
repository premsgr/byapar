import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Phone notifications through Firebase. While the app is closed, Android shows them by itself.
class Push {
  static const _storage = FlutterSecureStorage();

  /// Asks for permission and starts listening. [onId] gets the id the server sends to, [onMessage] the
  /// text of one that arrives while the app is open, and [onOpened] is called when one is tapped.
  /// The data says what to open.
  Future<void> start({
    required void Function(String id) onId,
    required void Function(String text, Map<String, dynamic> data) onMessage,
    required void Function(Map<String, dynamic> data) onOpened,
  }) async {
    try {
      await Firebase.initializeApp();
    } catch (_) {
      return; // Built without google-services.json: there are no notifications.
    }
    try {
      final messaging = FirebaseMessaging.instance;
      FirebaseMessaging.onMessage.listen((m) => onMessage(m.notification?.body ?? '', m.data));
      FirebaseMessaging.onMessageOpenedApp.listen((m) => onOpened(m.data));
      final opened = await messaging.getInitialMessage();
      if (opened != null) onOpened(opened.data);
      // Kept, because Firebase may only tell us when it changes.
      final saved = await _storage.read(key: 'push');
      if (saved != null) onId(saved);
      messaging.onRegistered.listen((id) {
        onId(id);
        _storage.write(key: 'push', value: id).ignore();
      });
      await messaging.requestPermission();
      await messaging.register();
    } catch (_) {
      // Offline, or no Google services on this phone. The app works without, and tries again next time.
    }
  }
}
