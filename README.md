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

### Status per layanan (dicek via API, bukan asumsi)

| Layanan | Status | Catatan |
|---|---|---|
| Firestore | ✅ jalan | `FIRESTORE_NATIVE`, `asia-southeast2` |
| Firestore rules | ✅ deployed | anonim: `products`/`reviews` 200, sisanya 403 |
| Cloud Storage | ❌ belum | butuh billing |
| Cloud Functions | ❌ belum | butuh billing |
| **Firebase Auth** | ❌ **belum** | `identityPlatform:initializeAuth` → `BILLING_NOT_ENABLED`. App akan **diam-diam jatuh ke mode lokal** (`Auth.firebaseOn = false`) |

> ⚠️ Auth juga butuh billing. Tanpa itu, login/registrasi tidak tersimpan ke server
> dan notifikasi FCM mustahil. Ini blocker utama — bukan pilihan.


## Fase 1 — Data layer Firestore ✅

Fase 0 = fondasi (rules + Functions). **Fase 1 = app benar-benar baca/tulis
Firestore**, bukan data di memori lagi.

### Pola: cache-mirror + write-through

View nggak diubah. Yang berubah ada di bawahnya:

```
view  →  app.cart.add(p) / o.status = 'Dikirim' / app.addresses.add(a)
      →  RemoteList / setter model  (hook write-through)
      →  repository  →  Firestore
      →  snapshot balik  →  SyncGuard  →  cache lokal diperbarui
```

`SyncGuard` mematikan hook selama data dari server ditulis ke cache, jadi
nggak ada loop tulis. Lihat `lib/data/sync.dart`.

```
lib/core/env.dart                # USE_EMULATOR, host emulator (10.0.2.2 di Android)
lib/data/refs.dart               # semua path Firestore di satu tempat
lib/data/repositories.dart       # katalog, user, alamat, cart, wishlist,
                                 # pesanan, notifikasi, chat, preferensi
lib/data/sync.dart               # RemoteList, RemoteSet, SyncGuard
lib/controllers/app_controller.dart  # AppState.attach(uid, isAdmin:) / detach()
```

### Data yang sudah nyambung

| Data | Path | Akses |
|---|---|---|
| Katalog produk | `products/{id}` | baca publik, tulis admin |
| Config toko | `config/store` | baca login, tulis admin |
| Voucher | `vouchers/{code}` | baca login, tulis admin |
| Profil & role | `users/{uid}` | diri sendiri; `role`/`points`/`earned` dikunci rules |
| Alamat | `users/{uid}/addresses/{id}` | diri sendiri |
| Keranjang | `users/{uid}/cart/{id}` | diri sendiri |
| Wishlist | `users/{uid}/wishlist/{productId}` | diri sendiri |
| Preferensi (metode bayar, alamat utama, toggle notif) | `users/{uid}/prefs/settings` | diri sendiri |
| Pesanan + status/rating/resi/bukti | `orders/{id}` | pemilik baca; admin baca semua |
| Chat Penjual/Admin | `chats/{uid}_{room}/messages` | diri sendiri |
| Notifikasi | `notifications/{id}` | baca + tandai dibaca; **create hanya server** |

`adminBank` dan `promoCodes` sekarang di-override dari `config/store`, jadi
ganti rekening/promo cukup di Firestore, tanpa build ulang.

### Jalan pakai emulator (tanpa billing)

Auth di project asli masih kena `BILLING_NOT_ENABLED`, jadi fase 1 diuji lawan
emulator — Auth + Firestore + rules semuanya jalan lokal.

```bash
# 1. Firebase CLI butuh Java 21+. Di mesin ini `java` default masih 17,
#    jadi pakai JBR bawaan Android Studio:
export PATH="/c/Program Files/Android/Android Studio/jbr/bin:$PATH"

# 2. emulator: Firestore 8090, Auth 9099, UI http://localhost:4000
firebase emulators:start --only auth,firestore

# 3. seed katalog + config + voucher (7 dokumen)
node tool/seed_emulator.mjs

# 4. uji security rules (12 cek positif & negatif)
node tool/verify_rules.mjs

# 5. cek semua query yang dipakai app (nangkep stream yang ditolak rules)
node tool/probe_queries.mjs

# 6. jalankan app ke emulator
flutter run -d chrome --dart-define=USE_EMULATOR=true
```

### 2 bug rules fase 0 yang ketemu waktu tes fase 1

Ketemu dari tes nyata lawan emulator — dua-duanya bikin **semua** data server
ditolak (`PERMISSION_DENIED`), jadi app kelihatan seperti "server mati":

1. `request.auth.token.role` — kalau custom claim `role` belum ada (semua user
   baru), akses properti yang nggak ada itu **error**, bukan `false`, jadi
   `admin()` bikin request ditolak. Fix: `request.auth.token.get('role','')`
   (sama untuk `email` dan `email_verified`).
2. `get(/databases/.../chats/$(chatId)).data.userId` — kalau dokumen chat belum
   dibuat, `get()` = null dan `.data` bikin rules error → stream pesan selalu
   gagal. Fix: `isChatOwner()` ngecek `exists()` dulu, dan app bikin dokumen
   chat (`ChatRepository.ensureRoom`) sebelum berlangganan pesan.

- Port Firestore **8090**, bukan 8080: 8080 masuk *excluded port range* Windows
  (dipakai Microsoft-HTTPAPI) → emulator gagal bind.
- Android emulator otomatis pakai `10.0.2.2` (lihat `lib/core/env.dart`).
- Ada banner merah kalau Firestore nolak/mati, biar nggak diam-diam mode lokal.

### Belum di fase 1 (fase 2)

Poin/ledger/escrow (harus lewat Functions), klaim voucher atomik, foto produk
(butuh Storage), notifikasi & FCM (butuh Functions), upload bukti bayar
(sekarang masih path lokal).

## Perintah

```bash
flutter pub get && flutter analyze && flutter run
firebase deploy --only firestore    # rules + indexes
firebase emulators:start            # test lokal (UI: http://localhost:4000)
```

## Catatan build Android (jangan diubah tanpa alasan)

- **AGP wajib `9.1.1`** — Flutter 3.50.1 menolak `9.1.0`
  (`AGP version 9.1.0 is lower than Flutter's minimum supported version 9.1.1`).
- **NDK `28.2.13676358`** wajib terpasang (`flutter.ndkVersion`), dipakai `google_mlkit`.
  Install: `sdkmanager --install "ndk;28.2.13676358"` — di git-bash harus lewat
  file `.bat`, karena `;` ke-split di shell.
- `npx tsc` **jangan** dipakai di repo ini; `npx` mengunduh paket `tsc@2.0.4` yang
  bukan compiler. Pakai `npm run build` di folder `functions/`.
