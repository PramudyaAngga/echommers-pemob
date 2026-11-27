import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Semua path Firestore dipusatkan di sini — biar tidak ada string
/// koleksi yang tersebar di banyak file.
class Refs {
  const Refs._();

  static FirebaseFirestore get db => FirebaseFirestore.instance;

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

  static String? get uid => FirebaseAuth.instance.currentUser?.uid;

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