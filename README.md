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
functions/src/index.ts   # health, onUserCreated, setUserRole, seedCatalog,
                         # placeOrder, claimVoucher, setOrderStatus, getWallet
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
lib/core/env.dart                # default emulator (USE_CLOUD buat cloud), host (10.0.2.2 di Android)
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

### Jalanin app + backend: satu perintah

```powershell
.\dev.ps1                        # emulator (nyala sendiri) + seed + flutter run
.\dev.ps1 -Admin aku@gmail.com   # sekalian naikin akun itu jadi admin
.\dev.ps1 -NoRun                 # cuma siapin backend-nya
.\dev.ps1 -Reset                 # mulai dari nol: matiin emulator, nyalain lagi
```

App-nya **default ke emulator** (`lib/core/env.dart`), jadi nggak ada lagi flag
`--dart-define=USE_EMULATOR=true` yang gampang lupa: `flutter run -d chrome`
polos pun sudah nembak emulator. Auth di project cloud masih kena
`BILLING_NOT_ENABLED`, jadi emulator yang dipakai buat kerja sehari-hari —
kalau memang mau nembak cloud: `--dart-define=USE_CLOUD=true`.

Data uji hidup di `.emulator-data/`: akun, pesanan, dan role admin ikut kebawa
tiap emulator nyala lagi. Tutup jendela "Emulator Firebase" pakai **Ctrl+C**
biar datanya kesimpan.

### Bikin akun admin (peran nempel di akun, bukan tombol di app)

Nggak ada tombol "jadi admin" di dalam app — dan memang nggak boleh ada.
Peran dibaca dari `users/{uid}.role` yang **cuma bisa ditulis server** (rules
menolak kalau klien coba), jadi pelanggan nggak bisa naik jadi admin sendiri.

Alurnya:

1. **Pelanggan biasa:** daftar di app (tombol Daftar) → login → langsung masuk
   toko. Selesai, nggak ada lagi yang perlu diatur.
2. **Akun admin:** pakai email yang ada di `adminEmails` (`lib/core/constants.dart`),
   **atau** daftar dulu seperti biasa lalu naikkan perannya sekali dari terminal:

   ```powershell
   node tool/make_admin.mjs emailadminlo@gmail.com
   node tool/make_admin.mjs --daftar                   # lihat semua akun
   node tool/make_admin.mjs emailadminlo@gmail.com --cabut   # balik jadi pelanggan
   ```

   Habis itu login pakai akun itu → **langsung panel Admin**, tanpa menu tambahan.
   (Atau sekali jalan: `.\dev.ps1 -Admin emailadminlo@gmail.com`)

Routing-nya satu tempat: `Auth.isAdmin ? AdminShell() : Shell()` — peran dibaca
sekali saat login/start, jadi akun admin nggak pernah mampir ke halaman toko.

Langkah manualnya (kalau mau paham bagian dalamnya):

Auth di project asli masih kena `BILLING_NOT_ENABLED`, jadi semuanya diuji lawan
emulator — Auth + Firestore + Functions + rules jalan lokal.

```bash
# 1. Firebase CLI butuh Java 21+. Di mesin ini `java` default masih 17,
#    jadi pakai JBR bawaan Android Studio:
export PATH="/c/Program Files/Android/Android Studio/jbr/bin:$PATH"

# 2. WAJIB di mesin ini: tanpa ini Functions gagal load
#    ("Failed to load function definition ... Timeout after 10000")
export FUNCTIONS_DISCOVERY_TIMEOUT=120

# 3. emulator: Firestore 8090, Auth 9099, Functions 5001, UI http://localhost:4000
firebase emulators:start --only auth,firestore,functions

# 4. seed katalog + config + voucher (7 dokumen)
node tool/seed_emulator.mjs

# 5. uji security rules (25 cek positif & negatif)
node tool/verify_rules.mjs

# 6. cek semua query yang dipakai app (nangkep stream yang ditolak rules)
node tool/probe_queries.mjs

# 7. uji transaksi server (placeOrder, voucher, escrow, poin, refund) — 51 cek
node tool/verify_functions.mjs

# 8. uji alur bayar penuh (placeOrder → bukti → verifikasi → kirim → terima
#    → selesai + poin & escrow) — 19 cek
node tool/verify_payment.mjs

# 9. akses panel admin (verifikasi bukti bayar) di emulator:
#    jadikan akunmu admin, lalu reload app / keluar-masuk lagi
node tool/make_admin.mjs namamu@email.com
node tool/make_admin.mjs --daftar          # lihat semua akun emulator
node tool/make_admin.mjs namamu@email.com --cabut   # balik jadi pelanggan

# 10. jalankan app ke emulator
flutter run -d chrome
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

### Belum di fase 1 → sudah dikerjakan di fase 2

Poin/ledger/escrow, klaim voucher atomik, notifikasi perubahan status, dan
pembuatan pesanan server-authoritative — semua sudah jalan (lihat Fase 2).
Yang masih tersisa ada di bagian *Belum (fase 3)* di bawah.

## Fase 2 — Transaksi server-authoritative ✅

Prinsipnya: **klien cuma boleh mengirim niat** (`productId`, `qty`, metode
bayar, kode voucher, alamat). Harga, diskon, ongkir, total, stok, poin, dan
escrow **seluruhnya dihitung Cloud Functions** — jadi mau diakali dari DevTools
pun nggak bisa.

```bash
cd functions && npm run build     # tsc → lib/ ; JANGAN `npx tsc`
```

| Fungsi | Guna |
|---|---|
| `placeOrder` | Hitung harga dari katalog, cek stok, kunci stok, escrow_hold, notifikasi |
| `claimVoucher` | Klaim poin (`POIN######`) / voucher katalog, atomik dalam transaksi |
| `setOrderStatus` | Transisi status + efek uang (escrow release → poin, refund → stok balik) |
| `getWallet` | Ringkasan poin, escrow ditahan, refund, dana diteruskan |

Alur duitnya:

```
bayar       → ledger.escrow_hold(status: held)          dana "ditahan"
Diterima    → escrow_release + points_earn              dana ke penjual + poin pembeli
Refund      → escrow_refund + stok masuk kembali        dana balik + poin hangus
```

Ledger bersifat **append-only**. Karena itu, `getWallet` (dan salinan kotak
dompet di `AppState`) menghitung escrow = hold yang pesanannya **belum**
`escrowReleased`/`escrowRefunded` — kalau tidak, dana yang sudah dilepas ikut
dianggap masih ditahan.

`firestore.rules` ikut diperketat: `orders` → `allow create: if false` (hanya
Functions), pemilik cuma boleh mengubah `payProof`, `rating`, `complaint`,
`proof`. `role`, `points`, `earned`, `tier`, `isActive`, dan `ledger` tertutup
buat klien.

### Gotcha yang ketemu waktu ngetes fase 2

1. **Trigger auth vs seed manual balapan.** `onUserCreated` menulis
   `users/{uid}` (role `customer`). Kalau tes langsung menulis role `admin`
   sesudah signup, tulisan trigger bisa mendarat belakangan dan **menimpa**
   role — semua aksi admin jadi "Bukan pesanan Anda." Solusi: tunggu dokumen
   profilnya benar-benar ada (polling, lihat `waitProfile()` di
   `tool/verify_rules.mjs`), bukan tidur sekian detik — emulator yang baru
   dingin butuh waktu lebih lama.
2. **Firestore REST `PATCH` tanpa `updateMask` mengganti seluruh dokumen.**
   Field yang nggak dikirim dianggap **dihapus**, jadi `affectedKeys()` di
   rules ikut memuat field yang hilang dan request ditolak 403 — padahal
   klien yang "salah". Selalu kirim `?updateMask.fieldPaths=...`.
3. **`FUNCTIONS_DISCOVERY_TIMEOUT=120`** wajib di mesin ini, kalau tidak
   Functions gagal dinamis-load sama sekali (`Timeout after 10000`).
4. URL callable di emulator: `http://127.0.0.1:5001/<project>/<region>/<nama>`
   — bukan `/<project>/<nama>`.

### Belum (fase 3)

Foto produk & upload bukti bayar asli (butuh Cloud Storage + billing),
notifikasi push FCM, dan deploy Functions ke produksi (masih terkunci billing).

## Perintah

```bash
.\dev.ps1                            # emulator + seed + app (satu perintah)
flutter pub get && flutter analyze   # pasang paket & cek kode
flutter test                         # 35 widget test
firebase deploy --only firestore     # rules + indexes
firebase emulators:start             # manual (UI emulator: http://localhost:4000)
```

## Catatan build Android (jangan diubah tanpa alasan)

- **AGP wajib `9.1.1`** — Flutter 3.50.1 menolak `9.1.0`
  (`AGP version 9.1.0 is lower than Flutter's minimum supported version 9.1.1`).
- **NDK `28.2.13676358`** wajib terpasang (`flutter.ndkVersion`), dipakai `google_mlkit`.
  Install: `sdkmanager --install "ndk;28.2.13676358"` — di git-bash harus lewat
  file `.bat`, karena `;` ke-split di shell.
- `npx tsc` **jangan** dipakai di repo ini; `npx` mengunduh paket `tsc@2.0.4` yang
  bukan compiler. Pakai `npm run build` di folder `functions/`.
