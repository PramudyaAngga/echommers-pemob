import 'package:flutter/foundation.dart';

/// Konfigurasi runtime yang di-inject lewat `--dart-define`.
///
/// Jalan pakai Firebase Emulator (tidak butuh billing / kartu):
/// ```bash
/// firebase emulators:start
/// flutter run -d chrome --dart-define=USE_EMULATOR=true
/// ```
///
/// Emulator harus sudah hidup sebelum app dijalankan.
class Env {
  const Env._();

  /// true = semua trafik Auth & Firestore diarahkan ke emulator lokal.
  static const bool useEmulator = bool.fromEnvironment('USE_EMULATOR');

  /// Override host emulator manual. Kosong = otomatis (lihat [host]).
  static const String _hostOverride =
      String.fromEnvironment('EMULATOR_HOST', defaultValue: '');

  /// Host emulator.
  ///
  /// Android emulator tidak bisa menjangkau `127.0.0.1` mesin host —
  /// alamat khususnya `10.0.2.2`. Web/desktop cukup `127.0.0.1`.
  static String get host {
    if (_hostOverride.isNotEmpty) return _hostOverride;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return '10.0.2.2';
    }
    return '127.0.0.1';
  }

  static int get firestorePort => 8090;
  static int get authPort => 9099;
  static int get functionsPort => 5001;
}