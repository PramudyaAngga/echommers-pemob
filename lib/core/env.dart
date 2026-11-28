import 'package:flutter/foundation.dart';

/// Konfigurasi runtime. **Default-nya emulator lokal** — nggak butuh billing
/// atau kartu, dan semua data uji hidup di mesin sendiri:
/// ```powershell
/// .\dev.ps1     # nyalain emulator + seed + jalanin app, satu perintah
/// ```
///
/// Emulator harus hidup sebelum app jalan; `dev.ps1` yang ngurusin itu.
///
/// Nembak Firebase cloud cuma kalau diminta eksplisit:
/// `flutter run -d chrome --dart-define=USE_CLOUD=true`.
class Env {
  const Env._();

  static const bool _forceCloud = bool.fromEnvironment('USE_CLOUD');

  /// true = semua trafik Auth, Firestore & Functions diarahkan ke emulator
  /// lokal. Ini default-nya; nyalakan mode cloud cuma dengan
  /// `--dart-define=USE_CLOUD=true`.
  static const bool useEmulator = !_forceCloud;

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