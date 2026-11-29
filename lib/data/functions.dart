import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';

import '../core/env.dart';

/// Error dari Cloud Functions dengan pesan yang sudah ramah dibaca.
class FnsError implements Exception {
  final String message;
  final String code;

  FnsError(this.message, this.code);

  @override
  String toString() => message;
}

/// Pembungkus Cloud Functions fase 2.
///
/// Semua transaksi uang/poin (buat pesanan, klaim voucher, ubah status,
/// ringkasan dompet) lewat sini — bukan tulis langsung ke Firestore —
/// supaya angka dihitung server dan tidak bisa dipalsukan klien.
class Fns {
  const Fns._();

  /// Region Functions — sama dengan `setGlobalOptions({ region })` di index.ts.
  static const String region = 'asia-southeast2';

  static FirebaseFunctions? _instance;

  static FirebaseFunctions get instance =>
      _instance ??= FirebaseFunctions.instanceFor(region: region);

  static bool _emuWired = false;

  /// Arahkan ke emulator Functions (port 5001) saat `USE_EMULATOR=true`.
  static void wireEmulatorIfNeeded() {
    if (!Env.useEmulator || _emuWired) return;
    instance.useFunctionsEmulator(Env.host, Env.functionsPort);
    _emuWired = true;
  }

  static Future<Map<String, dynamic>> _call(
    String name,
    Map<String, dynamic> data,
  ) async {
    wireEmulatorIfNeeded();
    try {
      // Batas 25 detik: kalau server (Functions emulator / cloud) nggak
      // merespons, jangan biarkan user nunggu tanpa kabar. Pesan errornya
      // juga harus jujur — order bisa saja sudah tercatat di server, jadi
      // user disuruh cek dulu sebelum mengulang (mencegah pesanan dobel).
      final res = await instance
          .httpsCallable(name)
          .call<Map<String, dynamic>>(data)
          .timeout(const Duration(seconds: 25));
      return res.data;
    } on TimeoutException {
      throw FnsError(
        'Server lambat merespons (lebih dari 25 detik). Cek tab Pesanan '
        'dulu sebelum mengulang — pesanan bisa jadi sudah tercatat.',
        'deadline-exceeded',
      );
    } on FirebaseFunctionsException catch (e) {
      throw FnsError(e.message ?? 'Fungsi $name gagal (${e.code}).', e.code);
    }
  }

  /// Buat pesanan. Server menghitung harga, diskon, ongkir, total, escrow,
  /// poin, dan mengurangi stok.
  static Future<Map<String, dynamic>> placeOrder({
    required String orderId,
    required List<Map<String, dynamic>> items,
    required String method,
    String? voucherCode,
    String? address,
  }) =>
      _call('placeOrder', {
        'orderId': orderId,
        'items': items,
        'method': method,
        'voucherCode': ?voucherCode,
        'address': ?address,
      });
 
  /// Tukar poin jadi voucher (atomik: potong poin + bikin voucher sekaligus).
  static Future<Map<String, dynamic>> claimVoucher({
    required int pointsCost,
    required int value,
  }) =>
      _call('claimVoucher', {'pointsCost': pointsCost, 'value': value});

  /// Ubah status pesanan + efek sampingnya (escrow, poin, stok, notifikasi).
  static Future<Map<String, dynamic>> setOrderStatus({
    required String orderId,
    required String status,
    String? resi,
    String? courier,
    String? note,
  }) =>
      _call('setOrderStatus', {
        'orderId': orderId,
        'status': status,
        'resi': ?resi,
        'courier': ?courier,
        'note': ?note,
      });

  /// Ringkasan dompet dari server (poin, escrow, refund, dana ke penjual).
  static Future<Map<String, dynamic>> wallet() => _call('getWallet', const {});
}
