import 'package:flutter/material.dart';

import '../data/sync.dart';

/// Notifikasi dalam aplikasi.
///
/// `id` = document id di koleksi `notifications` (kosong = notifikasi lokal
/// yang dibentuk view, belum tersimpan di server).
class Nt {
  final String t, b, time, cat;
  final IconData ic;
  final String? tag, act;
  final String id;

  /// Dipasang NotificationRepository.
  static Future<void> Function(String id, bool read)? onRead;

  Nt(
    this.t,
    this.b,
    this.time,
    this.cat,
    this.ic, {
    this.tag,
    this.act,
    bool unread = false,
    this.id = '',
  }) : _unread = unread;

  bool _unread;

  bool get unread => _unread;
  set unread(bool v) {
    if (_unread == v) return;
    _unread = v;
    if (SyncGuard.applying || id.isEmpty) return;
    onRead?.call(id, !v);
  }

  Map<String, dynamic> toMap() => {
        'title': t,
        'body': b,
        'time': time,
        'cat': cat,
        'tag': tag,
        'act': act,
        'read': !_unread,
      };

  static const _icons = <String, IconData>{
    'promo': Icons.local_offer_outlined,
    'pesanan': Icons.receipt_long_outlined,
    'pembayaran': Icons.account_balance_wallet_outlined,
    'pengiriman': Icons.local_shipping_outlined,
    'sistem': Icons.shield_outlined,
  };

  static Nt fromMap(String id, Map<String, dynamic> m) {
    final cat = (m['cat'] ?? 'sistem') as String;
    return Nt(
      (m['title'] ?? '') as String,
      (m['body'] ?? '') as String,
      (m['time'] ?? '') as String,
      cat,
      _icons[cat] ?? Icons.notifications_outlined,
      tag: m['tag'] as String?,
      act: m['act'] as String?,
      unread: !((m['read'] as bool?) ?? false),
      id: id,
    );
  }
}