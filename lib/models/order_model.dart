import '../data/sync.dart';
import 'product_model.dart';

/// Pesanan pelanggan.
///
/// Field yang bisa diubah dari UI ([status], [rating], [proof], [complaint],
/// [payProof], [resi], [courier]) punya setter yang langsung menulis ke
/// Firestore lewat [onPatch] — jadi view lama yang menulis
/// `o.status = 'Dikirim'` otomatis tersimpan tanpa diubah.
class Order {
  final String id, method;
  final List<Product> items;
  final int total;

  /// Pemilik pesanan (uid Firebase). Diisi AppState saat checkout.
  final String userId;
  final DateTime? createdAt;

  /// Kode voucher yang dipakai (kalau ada) & alamat pengiriman.
  /// Dikirim ke Functions `placeOrder` — server yang memvalidasi & menghitung.
  final String? voucherCode;
  final String? address;

  /// Dipasang oleh OrderRepository. `null` = mode lokal (tanpa Firestore).
  static Future<void> Function(String orderId, Map<String, dynamic> patch)?
      onPatch;

  Order(
    this.id,
    this.items,
    this.total,
    this.method, {
    this.userId = '',
    this.createdAt,
    this.voucherCode,
    this.address,
  });

  String _status = 'Menunggu Pembayaran';
  int _rating = 0;
  String? _proof, _complaint, _payProof, _resi, _courier;

  String get status => _status;
  set status(String v) {
    if (_status == v) return;
    _status = v;
    _patch('status', v);
  }

  int get rating => _rating;
  set rating(int v) {
    if (_rating == v) return;
    _rating = v;
    _patch('rating', v);
  }

  String? get proof => _proof;
  set proof(String? v) {
    _proof = v;
    _patch('proof', v);
  }

  String? get complaint => _complaint;
  set complaint(String? v) {
    _complaint = v;
    _patch('complaint', v);
  }

  String? get payProof => _payProof;
  set payProof(String? v) {
    _payProof = v;
    _patch('payProof', v);
  }

  String? get resi => _resi;
  set resi(String? v) {
    _resi = v;
    _patch('resi', v);
  }

  String? get courier => _courier;
  set courier(String? v) {
    _courier = v;
    _patch('courier', v);
  }

  void _patch(String field, Object? value) {
    if (SyncGuard.applying || id.isEmpty) return;
    onPatch?.call(id, {field: value});
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'userId': userId,
        'method': method,
        'total': total,
        'status': _status,
        'rating': _rating,
        if (_proof != null) 'proof': _proof,
        if (_complaint != null) 'complaint': _complaint,
        if (_payProof != null) 'payProof': _payProof,
        if (_resi != null) 'resi': _resi,
        if (_courier != null) 'courier': _courier,
        'items': [
          for (final p in items)
            {
              'productId': p.id,
              'name': p.name,
              'emoji': p.emoji,
              'price': p.price,
              'qty': 1,
            }
        ],
        if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
      };

  static Order fromMap(Map<String, dynamic> m) {
    final raw = (m['items'] as List?) ?? const [];
    final items = <Product>[
      for (final it in raw)
        if (it is Map)
          Product(
            (it['productId'] ?? '') as String,
            (it['name'] ?? '') as String,
            (it['emoji'] ?? '🩴') as String,
            (it['price'] as num?)?.toInt() ?? 0,
            0,
          ),
    ];
    final created = m['createdAt'];
    return Order(
      (m['id'] ?? '') as String,
      items,
      (m['total'] as num?)?.toInt() ?? 0,
      (m['method'] ?? '') as String,
      userId: (m['userId'] ?? '') as String,
      createdAt: created is String ? DateTime.tryParse(created) : null,
    )
      .._status = (m['status'] ?? 'Menunggu Pembayaran') as String
      .._rating = (m['rating'] as num?)?.toInt() ?? 0
      .._proof = m['proof'] as String?
      .._complaint = m['complaint'] as String?
      .._payProof = m['payProof'] as String?
      .._resi = m['resi'] as String?
      .._courier = m['courier'] as String?;
  }
}