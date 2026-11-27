/// Konfigurasi toko dari `config/store` (Firestore).
///
/// Nilai default = isi fase 0 (lihat functions/src/index.ts seed).
class StoreConfig {
  const StoreConfig({
    this.storeName = 'Swanvacation',
    this.adminBank = 'BCA 1234567890 a.n. Admin Swanvacation',
    this.freeShippingMin = 500000,
    this.flatShipping = 10000,
    this.paymentTimeoutMinutes = 30,
    this.checkoutTimeoutMinutes = 15,
    this.pointsPerRupiah = 10000,
    this.promoCodes = const {'DISKONSUMMER': 15000},
  });

  final String storeName, adminBank;
  final int freeShippingMin, flatShipping;
  final int paymentTimeoutMinutes, checkoutTimeoutMinutes, pointsPerRupiah;
  final Map<String, int> promoCodes;

  int shippingFor(int subtotal) =>
      subtotal >= freeShippingMin ? 0 : flatShipping;

  static StoreConfig fromMap(Map<String, dynamic> m) => StoreConfig(
        storeName: (m['storeName'] ?? 'Swanvacation') as String,
        adminBank:
            (m['adminBank'] ?? 'BCA 1234567890 a.n. Admin Swanvacation') as String,
        freeShippingMin: (m['freeShippingMin'] as num?)?.toInt() ?? 500000,
        flatShipping: (m['flatShipping'] as num?)?.toInt() ?? 10000,
        paymentTimeoutMinutes:
            (m['paymentTimeoutMinutes'] as num?)?.toInt() ?? 30,
        checkoutTimeoutMinutes:
            (m['checkoutTimeoutMinutes'] as num?)?.toInt() ?? 15,
        pointsPerRupiah: (m['pointsPerRupiah'] as num?)?.toInt() ?? 10000,
        promoCodes: {
          for (final e in ((m['promoCodes'] as Map?) ?? const {}).entries)
            e.key as String: (e.value as num).toInt(),
        },
      );
}