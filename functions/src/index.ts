/**
 * Swanvacation (E-Chommers) — Cloud Functions
 * Fase 0: fondasi. Health check, user provisioning, role management, seed katalog.
 *
 * Deploy:  cd functions && npm run build && firebase deploy --only functions
 * Emulator: firebase emulators:start
 */
import { setGlobalOptions } from 'firebase-functions/v2';
import { onRequest, onCall, HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import * as functionsV1 from 'firebase-functions/v1';
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore, FieldValue } from 'firebase-admin/firestore';

initializeApp();

const db = getFirestore();
const REGION = 'asia-southeast2'; // Jakarta — dekat user Indonesia

setGlobalOptions({ region: REGION, maxInstances: 10 });

/** Email yang boleh menjadi admin pertama (bootstrap, sebelum custom claim ada). */
const BOOTSTRAP_ADMIN_EMAILS = [
  'g20dgu@gmail.com',
  'farrelfarhan102@gmail.com',
];

const VALID_ROLES = ['customer', 'admin', 'seller'] as const;
type Role = (typeof VALID_ROLES)[number];

// ---------------------------------------------------------------------------
// Health check — dipakai untuk memverifikasi deploy & rules.
// ---------------------------------------------------------------------------
export const health = onRequest({ cors: true, invoker: 'public' }, (_req, res) => {
  res.status(200).json({
    ok: true,
    service: 'swanvacation-functions',
    region: REGION,
    project: process.env.GCLOUD_PROJECT ?? 'pemob-61501',
    time: new Date().toISOString(),
  });
});

// ---------------------------------------------------------------------------
// Provisioning: buat dokumen users/{uid} otomatis saat akun baru dibuat.
// Client juga boleh membuat sendiri (lihat firestore.rules), ini jaring pengaman.
// ---------------------------------------------------------------------------
export const onUserCreated = functionsV1
  .region(REGION)
  .auth.user()
  .onCreate(async (user) => {
    const ref = db.collection('users').doc(user.uid);

    await ref.set(
      {
        uid: user.uid,
        email: user.email ?? '',
        name: user.displayName ?? (user.email ? user.email.split('@')[0] : 'Pengguna'),
        phone: user.phoneNumber ?? '',
        role: 'customer' as Role,
        points: 0,
        earned: 0,
        tier: 'Regular Member',
        isActive: true,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
        lastLoginAt: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
  });

// ---------------------------------------------------------------------------
// Set role user (custom claim). Mengatur otorisasi level server.
// Pemanggil harus admin (claim) ATAU bootstrap admin (email terverifikasi).
// ---------------------------------------------------------------------------
export const setUserRole = onCall(async (request: CallableRequest<{ uid: string; role: string }>) => {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError('unauthenticated', 'Harus login dulu.');
  }

  const callerRole = auth.token.role as string | undefined;
  const callerEmailVerified = auth.token.email_verified === true;
  const callerEmail = (auth.token.email as string | undefined)?.toLowerCase() ?? '';
  const isBootstrapAdmin =
    callerEmailVerified && BOOTSTRAP_ADMIN_EMAILS.includes(callerEmail);

  if (callerRole !== 'admin' && !isBootstrapAdmin) {
    throw new HttpsError('permission-denied', 'Hanya admin yang boleh mengubah role.');
  }

  const { uid, role } = request.data ?? {};
  if (!uid || typeof uid !== 'string') {
    throw new HttpsError('invalid-argument', 'uid wajib diisi.');
  }
  if (!VALID_ROLES.includes(role as Role)) {
    throw new HttpsError('invalid-argument', `role harus salah satu dari: ${VALID_ROLES.join(', ')}`);
  }

  const userRef = db.collection('users').doc(uid);
  const snapshot = await userRef.get();
  if (!snapshot.exists) {
    throw new HttpsError('not-found', `Dokumen user ${uid} tidak ditemukan.`);
  }

  await getAuth().setCustomUserClaims(uid, { role });
  await userRef.update({ role, updatedAt: FieldValue.serverTimestamp() });

  return { ok: true, uid, role };
});

// ---------------------------------------------------------------------------
// Seed katalog: migrasi 5 produk + config toko dari constants.dart ke Firestore.
// Idempoten — aman dijalankan berulang (pakai ID tetap).
// ---------------------------------------------------------------------------
const SEED_PRODUCTS = [
  {
    id: '1',
    name: 'Cloud Marshmallow Slide',
    emoji: '🩴',
    price: 350000,
    rating: 4.9,
    stock: 50,
    category: 'Wanita',
    desc: 'Bantalan ekstra empuk',
    variants: { sizes: ['EU 38'], colors: ['Pastel Yellow'] },
    visualKeywords: ['slide', 'slipper', 'sandal', 'flip', 'foam', 'footwear', 'white'],
    isActive: true,
  },
  {
    id: '2',
    name: 'Pastel Blossom Clogs',
    emoji: '👡',
    price: 280000,
    rating: 4.9,
    stock: 40,
    category: 'Wanita',
    desc: 'Termasuk 3 free charms',
    variants: { sizes: ['EU 37'], colors: ['Soft Pink'] },
    visualKeywords: ['clog', 'shoe', 'footwear', 'flower', 'pink', 'sandal'],
    isActive: true,
  },
  {
    id: '3',
    name: 'Sunshine Foam Slide',
    emoji: '🩴',
    price: 420000,
    rating: 4.8,
    stock: 30,
    category: 'Unisex',
    desc: 'Desain ergonomis stylish',
    variants: { sizes: ['EU 39'], colors: ['Sunshine'] },
    visualKeywords: ['slide', 'sandal', 'flip', 'foam', 'yellow', 'footwear'],
    isActive: true,
  },
  {
    id: '4',
    name: 'Daisy Jibbitz Charm Set',
    emoji: '🌼',
    price: 45000,
    rating: 4.9,
    stock: 100,
    category: 'Unisex',
    desc: 'Pin & charm 12mm',
    variants: { sizes: ['All Size'], colors: ['Sunshine Yellow'] },
    visualKeywords: ['flower', 'daisy', 'charm', 'jewelry', 'accessory', 'badge', 'petal', 'yellow'],
    isActive: true,
  },
  {
    id: '5',
    name: 'Marshmallow Strap Slide',
    emoji: '🩴',
    price: 195000,
    rating: 4.9,
    stock: 60,
    category: 'Pria',
    desc: 'Tali lembut anti lecet',
    variants: { sizes: ['EU 38'], colors: ['Nude'] },
    visualKeywords: ['strap', 'sandal', 'slide', 'footwear', 'slipper', 'beige'],
    isActive: true,
  },
] as const;

export const seedCatalog = onCall(async (request: CallableRequest) => {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError('unauthenticated', 'Harus login dulu.');
  }

  const callerRole = auth.token.role as string | undefined;
  const callerEmail = (auth.token.email as string | undefined)?.toLowerCase() ?? '';
  const isBootstrapAdmin =
    auth.token.email_verified === true && BOOTSTRAP_ADMIN_EMAILS.includes(callerEmail);

  if (callerRole !== 'admin' && !isBootstrapAdmin) {
    throw new HttpsError('permission-denied', 'Hanya admin yang boleh seed katalog.');
  }

  const batch = db.batch();

  for (const p of SEED_PRODUCTS) {
    const { id, ...data } = p;
    batch.set(
      db.collection('products').doc(id),
      {
        ...data,
        reviewCount: 0,
        photos: [],
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
  }

  // Konfigurasi toko — pindahan dari constants.dart
  batch.set(
    db.collection('config').doc('store'),
    {
      storeName: 'Swanvacation',
      adminBank: 'BCA 1234567890 a.n. Admin Swanvacation',
      freeShippingMin: 500000,
      flatShipping: 10000,
      paymentTimeoutMinutes: 30,
      checkoutTimeoutMinutes: 15,
      pointsPerRupiah: 10000,
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true },
  );

  // Kode promo — pindahan dari constants.dart
  batch.set(
    db.collection('vouchers').doc('DISKONSUMMER'),
    {
      code: 'DISKONSUMMER',
      type: 'fixed',
      value: 15000,
      perUserLimit: 1,
      minSpend: 0,
      isActive: true,
      expiresAt: null,
      createdAt: FieldValue.serverTimestamp(),
    },
    { merge: true },
  );

  await batch.commit();

  return {
    ok: true,
    products: SEED_PRODUCTS.length,
    config: 1,
    vouchers: 1,
  };
});
