import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// Batas ukuran bukti bayar (byte asli). Dokumen Firestore maksimal 1 MiB dan
/// base64 membengkak ~33%, jadi 500 KB masih aman disimpan di dokumen pesanan.
const int kProofMaxBytes = 500 * 1024;

/// Ubah byte gambar jadi data URL (`data:image/jpeg;base64,...`).
///
/// Bukti bayar disimpan sebagai data URL di dokumen pesanan — bukan path file
/// lokal — karena path lokal & `Image.file` tidak ada di web, dan admin
/// biasanya memverifikasi dari perangkat lain.
///
/// `null` = gambar kosong atau kebesaran (pemanggil yang memberi tahu user).
String? proofDataUrl(
  Uint8List bytes, {
  String? mime,
  int maxBytes = kProofMaxBytes,
}) {
  if (bytes.isEmpty || bytes.length > maxBytes) return null;
  final m = (mime != null && mime.startsWith('image/'))
      ? mime
      : _mimeFromBytes(bytes);
  return 'data:$m;base64,${base64Encode(bytes)}';
}

/// Jenis gambar ditebak dari magic bytes, karena `XFile.mimeType` sering null.
String _mimeFromBytes(Uint8List b) {
  if (b.length > 3 && b[0] == 0xFF && b[1] == 0xD8) return 'image/jpeg';
  if (b.length > 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47) {
    return 'image/png';
  }
  if (b.length > 3 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) {
    return 'image/gif';
  }
  return 'image/jpeg';
}

/// Tampilkan bukti bayar dari referensi apa pun yang tersimpan: data URL
/// (cara sekarang), URL http (kalau nanti pindah ke Cloud Storage), atau path
/// file lama (cuma bisa dibuka di perangkat yang mengunggahnya).
Widget proofImage(String? ref, {double height = 180, BoxFit fit = BoxFit.cover}) {
  if (ref == null || ref.trim().isEmpty) return const SizedBox.shrink();

  final raw = ref.trim();
  if (raw.startsWith('data:')) {
    final comma = raw.indexOf(',');
    if (comma < 0) return _fallback('Bukti bayar rusak (data tidak lengkap)');
    try {
      final bytes = base64Decode(raw.substring(comma + 1));
      return Image.memory(
        bytes,
        height: height,
        width: double.infinity,
        fit: fit,
      );
    } catch (_) {
      return _fallback('Bukti bayar rusak (base64 tidak valid)');
    }
  }
  if (raw.startsWith('http')) {
    return Image.network(
      raw,
      height: height,
      width: double.infinity,
      fit: fit,
      errorBuilder: (_, _, _) => _fallback('Bukti bayar tidak bisa dimuat'),
    );
  }
  return _fallback(
    'Bukti tersimpan sebagai file lokal:\n$raw\n'
    '(hanya bisa dibuka di HP yang mengunggahnya)',
  );
}

Widget _fallback(String msg) => Container(
      height: 150,
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: Text(
        msg,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 12, color: Colors.black54),
      ),
    );