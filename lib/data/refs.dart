import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Semua path Firestore dipusatkan di sini — biar tidak ada string
/// koleksi yang tersebar di banyak file.
class Refs {
  const Refs._();

  // ── kait test: bikin repository bisa diuji tanpa Firebase asli ──
  static FirebaseFirestore? _dbOverride;
  static String? _uidOverride;

  /// Pakai backend palsu (fake_cloud_firestore) + uid tetap. Khusus test.
  @visibleForTesting
  static void useTestBackend(FirebaseFirestore db, String? uid) {
    _dbOverride = db;
    _uidOverride = uid;
  }

  @visibleForTesting
  static void resetTestBackend() {
    _dbOverride = null;
    _uidOverride = null;
  }

  static FirebaseFirestore get db => _dbOverride ?? FirebaseFirestore.instance;

  static CollectionReference<Map<String, dynamic>> get products =>
      db.collection('products');

  static DocumentReference<Map<String, dynamic>> get storeConfig =>
      db.collection('config').doc('store');

  static CollectionReference<Map<String, dynamic>> get vouchers =>
      db.collection('vouchers');

  static CollectionReference<Map<String, dynamic>> get orders =>
      db.collection('orders');

  static CollectionReference<Map<String, dynamic>> get notifications =>
      db.collection('notifications');

  static CollectionReference<Map<String, dynamic>> get chats =>
      db.collection('chats');

  static String? get uid =>
      _uidOverride ?? FirebaseAuth.instance.currentUser?.uid;

  static CollectionReference<Map<String, dynamic>> get users =>
      db.collection('users');

  static DocumentReference<Map<String, dynamic>>? get userDoc {
    final u = uid;
    return u == null ? null : users.doc(u);
  }

  /// Subkoleksi pribadi: addresses, cart, wishlist.
  static CollectionReference<Map<String, dynamic>>? userSub(String name) =>
      userDoc?.collection(name);

  static DocumentReference<Map<String, dynamic>>? get prefs =>
      userDoc == null ? null : userDoc!.collection('prefs').doc('settings');
}