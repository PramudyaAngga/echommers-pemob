# 🛒 E-Chommers — Swanvacation (Pemrograman Mobile)

Aplikasi e-commerce sandal — Flutter (Dart) + Firebase backend.

- **Working copy aktif:** `C:\Users\suito\sandalbarunofb`
- **Firebase project:** `pemob-61501` — https://console.firebase.google.com/project/pemob-61501
- **Region Functions:** `asia-southeast2` (Jakarta)
- **App Android:** `com.example.sandalbarunofb`

> Project lama `swan-4df0f` (punya teammate, nggak bisa diakses) sudah diganti ke `pemob-61501`.

## Struktur Backend

```
firebase.json            # config deploy + emulator
.firebaserc              # project binding (pemob-61501)
firestore.rules          # aturan akses data (deny-by-default, role via custom claim)
firestore.indexes.json   # composite index
storage.rules            # aturan file (bukti bayar privat, foto produk publik)
functions/src/index.ts   # health, onUserCreated, setUserRole, seedCatalog
```

## Perlu action manual

1. **Aktifkan billing (Blaze)** — ini akar masalahnya. `projects/pemob-61501/billingInfo` → `billingEnabled: false`, jadi Cloud Storage & Cloud Functions **nggak bisa dibuat/deploy** (error: *"The billing account for the owning project is disabled in state absent"*).
   - Buka https://console.firebase.google.com/project/pemob-61501/usage/details → **Upgrade** → Blaze.
   - Butuh kartu. Selama masih Spark: Firestore + Auth + rules jalan normal, tapi Storage & Functions mati.
2. **Setelah Blaze aktif**, jalankan:
   ```bash
   firebase deploy --only storage,functions
   ```
   Storage bucket default (`pemob-61501.firebasestorage.app`) akan dibuat otomatis saat deploy, atau klik *Get Started* di menu Storage.

> Sudah aktif & terverifikasi: **Firestore** (`asia-southeast2`, `FIRESTORE_NATIVE`), **rules** (deployed, deny-by-default), **katalog seed** (5 produk + config + 1 voucher).

## Perintah

```bash
flutter pub get && flutter analyze && flutter run
firebase deploy --only firestore    # rules + indexes
firebase emulators:start            # test lokal (UI: http://localhost:4000)
```
