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

1. **Aktifkan Storage:** Console → Storage → *Get Started* → lokasi `asia-southeast2`, lalu `firebase deploy --only storage`
2. **Upgrade ke Blaze** (wajib untuk Cloud Functions & push notif), lalu:
   ```bash
   cd functions && npm install && npm run build && cd .. && firebase deploy --only functions
   ```

## Perintah

```bash
flutter pub get && flutter analyze && flutter run
firebase deploy --only firestore    # rules + indexes
firebase emulators:start            # test lokal (UI: http://localhost:4000)
```
