import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const _storage = FlutterSecureStorage();

/// The language of this phone. The app rebuilds every open screen when it changes.
final isEnglish = ValueNotifier(false);

/// The text in the chosen language. Call it while building, so that it follows a change.
String tr(String nepali, String english) => isEnglish.value ? english : nepali;

Future<void> loadLanguage() async {
  try {
    isEnglish.value = await _storage.read(key: 'language') == 'en';
  } catch (_) {
    // Unreadable storage: Nepali.
  }
}

void setEnglish(bool value) {
  isEnglish.value = value;
  _storage.write(key: 'language', value: value ? 'en' : 'ne').ignore();
}
