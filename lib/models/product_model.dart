import '../data/sync.dart';

/// Produk katalog.
///
/// `id` = document id di koleksi `products` (Firestore).
class Product {
  final String id, name, emoji;
  final int price;
  final double rating;

  /// Stok tersisa (0 = belum diatur, dianggap tersedia).
  final int stock;

  final String? desc, category;

  /// false = disembunyikan dari beranda oleh admin.
  final bool active;

  const Product(
    this.id,
    this.name,
    this.emoji,
    this.price,
    this.rating, {
    this.stock = 0,
    this.desc,
    this.category,
    this.active = true,
  });

  Map<String, dynamic> toMap() => {
        'name': name,
        'emoji': emoji,
        'price': price,
        'rating': rating,
        'stock': stock,
        if (desc != null) 'desc': desc,
        if (category != null) 'category': category,
        'active': active,
      };

  static Product fromMap(String id, Map<String, dynamic> m) => Product(
        id,
        (m['name'] ?? '') as String,
        (m['emoji'] ?? '🩴') as String,
        (m['price'] as num?)?.toInt() ?? 0,
        (m['rating'] as num?)?.toDouble() ?? 0,
        stock: (m['stock'] as num?)?.toInt() ?? 0,
        desc: m['desc'] as String?,
        category: m['category'] as String?,
        // Fase 0 (Functions) menulis `isActive`; admin app menulis `active`.
        active: (m['active'] as bool?) ?? (m['isActive'] as bool?) ?? true,
      );
}

/// Katalog awal — buat seed emulator & cache sebelum snapshot Firestore datang.
const defaultProducts = <Product>[
  Product('1', 'Cloud Marshmallow Slide', '🩴', 350000, 4.9),
  Product('2', 'Pastel Blossom Clogs', '👡', 280000, 4.9),
  Product('3', 'Sunshine Foam Slide', '🩴', 420000, 4.8),
  Product('4', 'Daisy Jibbitz Charm Set', '🌼', 45000, 4.9),
  Product('5', 'Marshmallow Strap Slide', '🩴', 195000, 4.9),
];

/// Cache produk (mirror Firestore). Instance diganti AppState saat attach
/// supaya `products.add/remove` ikut menulis ke server.
RemoteList<Product> products = RemoteList<Product>(initial: defaultProducts);

/// Foto produk (data URL). Masih lokal — butuh Firebase Storage untuk permanen.
final photos = <String, String>{};