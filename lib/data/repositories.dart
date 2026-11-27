import 'package:cloud_firestore/cloud_firestore.dart' hide Order;

import '../models/address_model.dart';
import '../models/message_model.dart';
import '../models/notification_model.dart';
import '../models/order_model.dart';
import '../models/product_model.dart';
import '../models/store_config.dart';
import 'refs.dart';

/// Data layer Fase 1: semua baca/tulis Firestore lewat sini.
///
/// Aturan main:
/// - View tetap memakai `app.*` & list global (tidak diubah).
/// - Setiap mutasi list/field diteruskan ke sini lewat hook write-through.
/// - Stream dari server menulis balik ke cache di dalam [SyncGuard], jadi
///   tidak ada echo tulis.

// ───────────────────────────── katalog ─────────────────────────────

class CatalogRepository {
  Stream<List<Product>> watchProducts() => Refs.products.snapshots().map(
        (s) => [
          for (final d in s.docs)
            if (Product.fromMap(d.id, d.data()).active)
              Product.fromMap(d.id, d.data()),
        ]..sort((a, b) => a.id.compareTo(b.id)),
      );

  Stream<StoreConfig> watchConfig() => Refs.storeConfig.snapshots().map(
        (s) => s.exists ? StoreConfig.fromMap(s.data()!) : const StoreConfig(),
      );

  Stream<Map<String, int>> watchVouchers() => Refs.vouchers.snapshots().map(
        (s) => {
          for (final d in s.docs)
            if (((d.data()['active'] as bool?) ?? true))
              d.id: (d.data()['value'] as num?)?.toInt() ?? 0,
        },
      );

  Future<void> createProduct(Product p) =>
      Refs.products.doc(p.id).set(p.toMap());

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

  Future<void> create(Order o) async {
    final uid = Refs.uid;
    if (o.id.isEmpty || uid == null) return;
    final data = o.toMap()
      ..['userId'] = o.userId.isEmpty ? uid : o.userId
      ..putIfAbsent(
          'createdAt', () => DateTime.now().toUtc().toIso8601String());
    await Refs.orders.doc(o.id).set(data, SetOptions(merge: true));
  }

  Future<void> patch(String id, Map<String, dynamic> data) async {
    if (id.isEmpty) return;
    await Refs.orders.doc(id).set(data, SetOptions(merge: true));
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