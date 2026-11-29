import 'package:cloud_firestore/cloud_firestore.dart' hide Order;

import '../models/address_model.dart';
import '../models/message_model.dart';
import '../models/notification_model.dart';
import '../models/order_model.dart';
import '../models/product_model.dart';
import '../models/store_config.dart';
import 'refs.dart';
import 'functions.dart';

/// Data layer Fase 1: semua baca/tulis Firestore lewat sini.
///
/// Aturan main:
/// - View tetap memakai `app.*` & list global (tidak diubah).
/// - Setiap mutasi list/field diteruskan ke sini lewat hook write-through.
/// - Stream dari server menulis balik ke cache di dalam [SyncGuard], jadi
///   tidak ada echo tulis.

// ───────────────────────────── katalog ─────────────────────────────

class CatalogRepository {
  /// Semua produk — termasuk yang disembunyikan (`active: false`).
  ///
  /// Dulu method ini ikut memfilter `active`, sehingga admin tidak pernah
  /// melihat produk yang disembunyikan dan tidak bisa menampilkan ulang.
  /// Filter untuk pelanggan dilakukan di [AppState].
  Stream<List<Product>> watchProducts() => Refs.products.snapshots().map(
        (s) => [
          for (final d in s.docs) Product.fromMap(d.id, d.data()),
        ]..sort((a, b) => a.id.compareTo(b.id)),
      );

  Stream<StoreConfig> watchConfig() => Refs.storeConfig.snapshots().map(
        (s) => s.exists ? StoreConfig.fromMap(s.data()!) : const StoreConfig(),
      );

  Stream<Map<String, int>> watchVouchers() => Refs.vouchers.snapshots().map(
        (s) => {
          for (final d in s.docs)
            // Field-nya `isActive` (ditulis seed & layar admin). Versi lama
            // membaca `active` yang tidak pernah ada → voucher nonaktif
            // tetap tampil ke pelanggan.
            if (((d.data()['isActive'] as bool?) ?? true))
              d.id: (d.data()['value'] as num?)?.toInt() ?? 0,
        },
      );

  /// Definisi voucher katalog — dipakai layar "Kelola Voucher" admin.
  Stream<List<VoucherEntry>> watchVoucherCatalog() =>
      Refs.vouchers.snapshots().map(
        (s) => [
          for (final d in s.docs) VoucherEntry(d.id, d.data()),
        ]..sort((a, b) => a.code.compareTo(b.code)),
      );

  Future<void> upsertVoucher(String code, Map<String, dynamic> data) =>
      Refs.vouchers.doc(code).set(data, SetOptions(merge: true));

  Future<void> deleteVoucher(String code) =>
      Refs.vouchers.doc(code).delete();

  Future<void> createProduct(Product p) =>
      Refs.products.doc(p.id).set(p.toMap());

  /// Simpan perubahan produk (tombol edit admin). `merge` supaya field yang
  /// tidak ikut diedit (mis. field khusus Functions) tidak hilang.
  Future<void> updateProduct(Product p) =>
      Refs.products.doc(p.id).set(p.toMap(), SetOptions(merge: true));

  Future<void> deleteProduct(String id) => Refs.products.doc(id).delete();

  /// Seed sekali jalan — dipakai tombol admin / emulator.
  Future<void> seedProducts() async {
    final batch = Refs.db.batch();
    for (final p in defaultProducts) {
      batch.set(Refs.products.doc(p.id), p.toMap());
    }
    await batch.commit();
  }
}

/// Entri voucher katalog (`vouchers/{code}`) untuk layar admin.
class VoucherEntry {
  final String code;
  final int value;
  final int minSpend;
  final int perUserLimit;
  final bool isActive;

  VoucherEntry(this.code, Map<String, dynamic> m)
      : value = (m['value'] as num?)?.toInt() ?? 0,
        minSpend = (m['minSpend'] as num?)?.toInt() ?? 0,
        perUserLimit = (m['perUserLimit'] as num?)?.toInt() ?? 1,
        isActive = (m['isActive'] as bool?) ?? true;

  Map<String, dynamic> toMap() => {
        'code': code,
        'type': 'fixed',
        'value': value,
        'minSpend': minSpend,
        'perUserLimit': perUserLimit,
        'isActive': isActive,
      };
}

// ───────────────────────────── profil user ─────────────────────────────

class UserProfile {
  const UserProfile({
    required this.uid,
    this.name = '',
    this.email = '',
    this.role = 'customer',
    this.points = 0,
    this.earned = 0,
    this.isActive = true,
  });

  final String uid, name, email, role;
  final int points, earned;
  final bool isActive;

  bool get isAdmin => role == 'admin';

  static UserProfile fromMap(String uid, Map<String, dynamic> m) => UserProfile(
        uid: uid,
        name: (m['name'] ?? '') as String,
        email: (m['email'] ?? '') as String,
        role: (m['role'] ?? 'customer') as String,
        points: (m['points'] as num?)?.toInt() ?? 0,
        earned: (m['earned'] as num?)?.toInt() ?? 0,
        isActive: (m['isActive'] as bool?) ?? true,
      );
}

class UserRepository {
  Stream<UserProfile?> watchProfile() {
    final doc = Refs.userDoc;
    if (doc == null) return const Stream.empty();
    return doc.snapshots().map(
          (s) => s.exists ? UserProfile.fromMap(s.id, s.data()!) : null,
        );
  }

  /// Baca profil sekali (bukan stream) — dipakai untuk memutuskan peran admin
  /// **sebelum** layar pertama dipilih.
  Future<UserProfile?> fetchProfile(String uid) async {
    final s = await Refs.users.doc(uid).get();
    return s.exists ? UserProfile.fromMap(s.id, s.data()!) : null;
  }

  /// Dipanggil setelah login/daftar. Tidak menimpa role/points kalau dokumen
  /// sudah ada (field itu hak server).
  Future<void> ensureProfile({
    required String uid,
    required String name,
    required String email,
  }) async {
    final doc = Refs.users.doc(uid);
    final snap = await doc.get();
    if (snap.exists) {
      await doc.set({'lastLoginAt': DateTime.now().toUtc().toIso8601String()},
          SetOptions(merge: true));
      return;
    }
    await doc.set({
      'name': name,
      'email': email,
      'role': 'customer',
      'points': 0,
      'earned': 0,
      'isActive': true,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Riwayat poin (`users/{uid}/pointsTx`).
  ///
  /// Hanya Functions yang menulis koleksi ini (rules: `write: if false`),
  /// jadi layar ini murni baca — tidak ada jalan memanipulasi saldo lewat
  /// klien. Diurutkan terbaru dulu.
  Stream<List<PointTx>> watchPointsTx() {
    final col = Refs.userSub('pointsTx');
    if (col == null) return const Stream.empty();
    return col.orderBy('at', descending: true).snapshots().map(
          (s) => [for (final d in s.docs) PointTx.fromMap(d.data())],
        );
  }
}

/// Satu mutasi poin. `delta` bertanda: positif = dapat, negatif = tukar.
class PointTx {
  final String type; // 'earn' | 'redeem'
  final int delta;
  final int? balanceAfter;
  final String? orderId;
  final String? code;
  final String at; // ISO-8601

  PointTx.fromMap(Map<String, dynamic> m)
      : type = (m['type'] ?? 'earn') as String,
        delta = (m['delta'] as num?)?.toInt() ?? 0,
        balanceAfter = (m['balanceAfter'] as num?)?.toInt(),
        orderId = m['orderId'] as String?,
        code = m['code'] as String?,
        at = _iso(m['at']);

  /// Functions menulis `at` sebagai serverTimestamp (Timestamp), kadang
  /// sudah berupa string ISO — keduanya diterima.
  static String _iso(Object? v) {
    if (v is Timestamp) return v.toDate().toIso8601String();
    if (v is String) return v;
    return '';
  }
}

// ───────────────────────────── alamat ─────────────────────────────

class AddressRepository {
  Stream<List<Address>> watch() {
    final col = Refs.userSub('addresses');
    if (col == null) return const Stream.empty();
    return col.orderBy('createdAt').snapshots().map(
          (s) => [for (final d in s.docs) Address.fromMap(d.id, d.data())],
        );
  }

  Future<void> add(Address a) async {
    final col = Refs.userSub('addresses');
    if (col == null) return;
    final doc = col.doc();
    a.id = doc.id;
    await doc.set({
      ...a.toMap(),
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> update(Address a) async {
    final col = Refs.userSub('addresses');
    if (col == null || a.id.isEmpty) return;
    await col.doc(a.id).set(a.toMap(), SetOptions(merge: true));
  }

  Future<void> remove(String id) async {
    final col = Refs.userSub('addresses');
    if (col == null || id.isEmpty) return;
    await col.doc(id).delete();
  }
}

// ───────────────────────────── wishlist & cart ─────────────────────────────

class WishlistRepository {
  Stream<List<String>> watch() {
    final col = Refs.userSub('wishlist');
    if (col == null) return const Stream.empty();
    return col.snapshots().map(
          (s) => [for (final d in s.docs) (d.data()['productId'] ?? d.id) as String],
        );
  }

  Future<void> add(String productId) async {
    final col = Refs.userSub('wishlist');
    if (col == null) return;
    await col.doc(productId).set({
      'productId': productId,
      'addedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> remove(String productId) async {
    final col = Refs.userSub('wishlist');
    if (col == null) return;
    await col.doc(productId).delete();
  }
}

class CartRepository {
  Stream<List<Product>> watch() {
    final col = Refs.userSub('cart');
    if (col == null) return const Stream.empty();
    return col.orderBy('addedAt').snapshots().map(
          (s) => [
            for (final d in s.docs)
              Product(
                (d.data()['productId'] ?? '') as String,
                (d.data()['name'] ?? '') as String,
                (d.data()['emoji'] ?? '🩴') as String,
                (d.data()['price'] as num?)?.toInt() ?? 0,
                0,
              ),
          ],
        );
  }

  Future<void> add(Product p) async {
    final col = Refs.userSub('cart');
    if (col == null) return;
    await col.doc().set({
      'productId': p.id,
      'name': p.name,
      'emoji': p.emoji,
      'price': p.price,
      'qty': 1,
      'addedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Hapus satu baris cart dengan produk tertentu.
  Future<void> removeOne(Product p) async {
    final col = Refs.userSub('cart');
    if (col == null) return;
    final snap = await col.where('productId', isEqualTo: p.id).limit(1).get();
    if (snap.docs.isNotEmpty) await snap.docs.first.reference.delete();
  }

  Future<void> clear() async {
    final col = Refs.userSub('cart');
    if (col == null) return;
    final snap = await col.get();
    final batch = Refs.db.batch();
    for (final d in snap.docs) {
      batch.delete(d.reference);
    }
    await batch.commit();
  }
}

// ───────────────────────────── pesanan ─────────────────────────────

class OrderRepository {
  /// Pelanggan: hanya pesanannya sendiri.
  ///
  /// Sengaja tanpa `orderBy` supaya tidak butuh composite index
  /// (`userId` + `createdAt`) — urutan dikerjakan di klien.
  Stream<List<Order>> watchMine() {
    final uid = Refs.uid;
    if (uid == null) return const Stream.empty();
    return Refs.orders
        .where('userId', isEqualTo: uid)
        .snapshots()
        .map((s) => [for (final d in s.docs) Order.fromMap(d.data())]
          ..sort(_newestFirst));
  }

  /// Admin: semua pesanan.
  Stream<List<Order>> watchAll() => Refs.orders.snapshots().map(
        (s) => [for (final d in s.docs) Order.fromMap(d.data())]
          ..sort(_newestFirst),
      );

  static int _newestFirst(Order a, Order b) =>
      (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0));

  /// Buat pesanan lewat Functions `placeOrder`.
  ///
  /// Klien HANYA mengirim niat (produk + jumlah + voucher). Harga, diskon,
  /// ongkir, total, pemotongan stok, dan escrow dihitung server; dokumen
  /// `orders/{id}` dibuat Functions (rules menolak create dari klien).
  Future<void> create(Order o) async {
    if (o.id.isEmpty || Refs.uid == null) return;

    // Produk yang sama beberapa kali = qty, bukan baris terpisah.
    final qty = <String, int>{};
    for (final p in o.items) {
      qty[p.id] = (qty[p.id] ?? 0) + 1;
    }
    if (qty.isEmpty) return;

    await Fns.placeOrder(
      orderId: o.id,
      items: [
        for (final e in qty.entries) {'productId': e.key, 'qty': e.value},
      ],
      method: o.method,
      voucherCode: o.voucherCode,
      address: o.address,
    );

    // Dokumen pesanan (harga, diskon, ongkir, total versi server) dibuat
    // Functions; snapshot masuk lewat stream `watchMine()` di AppState.
  }

  Future<void> patch(String id, Map<String, dynamic> data) async {
    if (id.isEmpty) return;

    // Perubahan status = transisi server-authoritative: escrow, poin, stok,
    // dan notifikasi diurus Functions `setOrderStatus`.
    final status = data['status'] as String?;
    if (status != null) {
      await Fns.setOrderStatus(
        orderId: id,
        status: status,
        resi: data['resi'] as String?,
        courier: data['courier'] as String?,
      );
      final rest = Map<String, dynamic>.of(data)
        ..remove('status')
        ..remove('resi')
        ..remove('courier');
      if (rest.isEmpty) return;
      data = rest;
    }

    await Refs.orders.doc(id).set(data, SetOptions(merge: true));
  }

  /// Pelanggan unggah bukti bayar: simpan bukti (data URL) lalu minta server
  /// memindahkan status ke `Menunggu Verifikasi`.
  ///
  /// Dua tulis ini di-`await` berurutan supaya kegagalannya kelihatan di UI —
  /// setter model (`o.status = ...`) menembak tanpa menunggu, jadi error-nya
  /// hilang diam-diam dan pesanan tetap 'Menunggu Pembayaran'.
  Future<void> submitProof(String id, String proof) async {
    if (id.isEmpty) {
      throw StateError('Pesanan belum tersimpan di server, coba ulangi checkout.');
    }
    await Refs.orders.doc(id).set({'payProof': proof}, SetOptions(merge: true));
    await Fns.setOrderStatus(orderId: id, status: 'Menunggu Verifikasi');
  }

  /// Pelanggan konfirmasi pesanan diterima: simpan foto bukti terima (data URL)
  /// lalu status `Diterima` lewat Functions.
  Future<void> confirmReceived(String id, String proof) async {
    if (id.isEmpty) {
      throw StateError('Pesanan belum tersimpan di server.');
    }
    await Refs.orders.doc(id).set({'proof': proof}, SetOptions(merge: true));
    await Fns.setOrderStatus(orderId: id, status: 'Diterima');
  }

  /// Pelanggan membatalkan pesanan (tombol batal / batas waktu 30 menit).
  /// Refund escrow dihitung Functions, bukan di sini.
  Future<void> cancel(String id) async {
    if (id.isEmpty) return;
    await Fns.setOrderStatus(
      orderId: id,
      status: 'Dibatalkan',
      note: 'Dibatalkan pelanggan',
    );
  }
}

/// Voucher yang dimiliki user (hasil tukar poin / klaim kode) — ditulis
/// Functions, klien hanya membaca.
class VoucherClaimRepository {
  Stream<Map<String, int>> watchMine() {
    final col = Refs.userSub('vouchers');
    if (col == null) return const Stream.empty();
    return col.snapshots().map((s) => {
          for (final d in s.docs)
            if ((d.data()['status'] ?? 'aktif') == 'aktif')
              d.id: (d.data()['value'] as num?)?.toInt() ?? 0,
        });
  }
}

/// Satu baris ledger server (escrow / poin).
class LedgerRow {
  final String type, status, orderId;
  final int amount;

  LedgerRow({
    required this.type,
    required this.status,
    required this.amount,
    required this.orderId,
  });
}

/// Ledger keuangan user — sumber angka "dompet" di layar profil.
/// Ditulis Functions; klien hanya menjumlahkan untuk ditampilkan.
class LedgerRepository {
  Stream<List<LedgerRow>> watchMine() {
    final uid = Refs.uid;
    if (uid == null) return const Stream.empty();
    return Refs.db
        .collection('ledger')
        .where('userId', isEqualTo: uid)
        .snapshots()
        .map((s) => [
              for (final d in s.docs)
                LedgerRow(
                  type: (d.data()['type'] ?? '') as String,
                  status: (d.data()['status'] ?? '') as String,
                  amount: (d.data()['amount'] as num?)?.toInt() ?? 0,
                  orderId: (d.data()['orderId'] ?? '') as String,
                ),
            ]);
  }
}

// ───────────────────────────── notifikasi ─────────────────────────────

class NotificationRepository {
  Stream<List<Nt>> watchMine() {
    final uid = Refs.uid;
    if (uid == null) return const Stream.empty();
    return Refs.notifications
        .where('userId', isEqualTo: uid)
        .limit(50)
        .snapshots()
        .map((s) => [for (final d in s.docs) Nt.fromMap(d.id, d.data())]);
  }

  /// Notifikasi dibuat SERVER (Cloud Functions) — rules menolak create dari
  /// client. Fase 1 hanya membaca & menandai sudah dibaca.
  Future<void> markRead(String id, bool read) async {
    if (id.isEmpty) return;
    await Refs.notifications.doc(id).set({'read': read}, SetOptions(merge: true));
  }
}

// ───────────────────────────── chat ─────────────────────────────

class ChatRepository {
  static const rooms = ['Penjual', 'Admin'];

  /// Pastikan dokumen `chats/{uid}_{room}` ada.
  ///
  /// Wajib dipanggil sebelum berlangganan pesan: rules mengecek dokumen
  /// parent (`exists` + `userId`), jadi kalau parent belum ada, query
  /// subcollection ditolak PERMISSION_DENIED.
  Future<void> ensureRoom(String room) => _chatId(room);

  Future<String> _chatId(String room) async {
    final uid = Refs.uid!;
    final id = '${uid}_$room';
    final doc = Refs.chats.doc(id);
    final snap = await doc.get();
    if (!snap.exists) {
      await doc.set({
        'userId': uid,
        'room': room,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      });
    }
    return id;
  }

  Stream<List<Msg>> watchRoom(String room) {
    final uid = Refs.uid;
    if (uid == null) return const Stream.empty();
    return Refs.chats
        .doc('${uid}_$room')
        .collection('messages')
        .orderBy('createdAt')
        .snapshots()
        .map((s) => [for (final d in s.docs) Msg.fromMap(d.data())]);
  }

  Future<void> send(String room, Msg m) async {
    final id = await _chatId(room);
    final uid = Refs.uid!;
    await Refs.chats.doc(id).collection('messages').add(m.toMap(uid));
    await Refs.chats.doc(id).set(
      {
        'lastMessage': m.text,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      },
      SetOptions(merge: true),
    );
  }

  // ── sisi admin ──

  /// Semua ruang chat (inbox admin), terbaru dulu.
  ///
  /// Rules: `chats` boleh dibaca admin — jadi panel admin melihat ruang
  /// milik semua pelanggan.
  Stream<List<ChatRoomDoc>> watchAllRooms() => Refs.chats
      .orderBy('updatedAt', descending: true)
      .snapshots()
      .map((s) => [for (final d in s.docs) ChatRoomDoc(d.id, d.data())]);

  /// Pesan dalam satu ruang, dipakai layar balas admin.
  Stream<List<Msg>> watchRoomById(String chatId) => Refs.chats
      .doc(chatId)
      .collection('messages')
      .orderBy('createdAt')
      .snapshots()
      .map((s) => [for (final d in s.docs) Msg.fromMap(d.data())]);

  /// Balasan admin. `Msg(text, false)` → field `from: 'support'`, jadi
  /// pelanggan melihatnya sebagai lawan bicara; `senderId` = uid admin
  /// (rules mewajibkan `senderId == uid` pengirim).
  Future<void> sendAsAdmin(String chatId, String text) async {
    final uid = Refs.uid!;
    final m = Msg(text, false);
    await Refs.chats.doc(chatId).collection('messages').add(m.toMap(uid));
    await Refs.chats.doc(chatId).set(
      {
        'lastMessage': text,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      },
      SetOptions(merge: true),
    );
  }
}

/// Ruang chat `chats/{uid}_{room}` untuk inbox admin.
class ChatRoomDoc {
  final String id;
  final String userId;
  final String room;
  final String lastMessage;
  final String updatedAt;

  ChatRoomDoc(this.id, Map<String, dynamic> m)
      : userId = (m['userId'] ?? '') as String,
        room = (m['room'] ?? '') as String,
        lastMessage = (m['lastMessage'] ?? '') as String,
        updatedAt = (m['updatedAt'] ?? '') as String;
}

// ───────────────────────────── preferensi ─────────────────────────────

class PrefsRepository {
  Stream<Map<String, dynamic>> watch() {
    final doc = Refs.prefs;
    if (doc == null) return const Stream.empty();
    return doc.snapshots().map((s) => s.data() ?? const {});
  }

  Future<void> save(Map<String, dynamic> data) async {
    final doc = Refs.prefs;
    if (doc == null) return;
    await doc.set(data, SetOptions(merge: true));
  }
}