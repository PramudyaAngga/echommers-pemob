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
import { getFirestore, FieldValue, type DocumentReference } from 'firebase-admin/firestore';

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

// ===========================================================================
// FASE 2 — transaksi server-authoritative.
//
// Semua angka uang & poin dihitung DI SINI, bukan di klien: harga diambil
// ulang dari koleksi `products`, diskon voucher divalidasi, stok dikurangi,
// escrow dicatat di `ledger`, dan notifikasi dibuat. Klien hanya mengirim
// niat (produk apa, berapa banyak, pakai voucher apa) — lihat firestore.rules
// yang menolak tulisan klien ke `orders.status`, `ledger`, dan `pointsTx`.
// ===========================================================================

type OrderItem = { productId: string; qty: number };

/** Tipe entri ledger. `escrow_*` = uang pesanan, `points_*` = poin member. */
type LedgerType =
  | 'escrow_hold'
  | 'escrow_release'
  | 'escrow_refund'
  | 'points_earn'
  | 'points_redeem';

/**
 * Transisi status yang sah. Transisi pelanggan dibatasi ketat (biar tidak bisa
 * melompat ke 'Selesai'), admin diberi keleluasaan untuk koreksi manual.
 */
const OWNER_TRANSITIONS: Record<string, string[]> = {
  'Menunggu Verifikasi': ['Menunggu Pembayaran'],
  Diterima: ['Dikirim'],
  Selesai: ['Diterima'],
  Komplain: ['Dikirim', 'Diterima'],
  Dibatalkan: ['Menunggu Pembayaran', 'Menunggu Verifikasi'],
};

const NOTIF = (userId: string, title: string, body: string, orderId?: string) => ({
  userId,
  title,
  body,
  cat: 'pesanan',
  read: false,
  time: new Date().toISOString(),
  at: FieldValue.serverTimestamp(),
  ...(orderId ? { orderId } : {}),
});

/**
 * Tukar poin jadi voucher ATAU klaim kode promo — atomik.
 *
 * Satu transaksi Firestore: baca poin → potong → bikin voucher → catat
 * ledger + pointsTx + notifikasi. Kalau poin kurang, seluruh transaksi batal
 * (tidak ada poin terpotong setengah jalan).
 */
export const claimVoucher = onCall(
  async (request: CallableRequest<{ pointsCost: number; value: number }>) => {
    const auth = request.auth;
    if (!auth) throw new HttpsError('unauthenticated', 'Harus login dulu.');

    const { pointsCost, value } = request.data ?? {};
    if (!Number.isInteger(pointsCost) || pointsCost <= 0) {
      throw new HttpsError('invalid-argument', 'pointsCost harus bilangan bulat positif.');
    }
    if (!Number.isInteger(value) || value <= 0 || value > 1_000_000) {
      throw new HttpsError('invalid-argument', 'Nilai voucher tidak masuk akal.');
    }

    const uid = auth.uid;
    const userRef = db.collection('users').doc(uid);
    const code = `POIN${(Date.now() % 900000) + 100000}`;

    await db.runTransaction(async (tx) => {
      const snap = await tx.get(userRef);
      if (!snap.exists) throw new HttpsError('not-found', 'Profil user belum ada.');
      const points = Number(snap.data()?.points ?? 0);
      if (points < pointsCost) {
        throw new HttpsError(
          'failed-precondition',
          `Poin belum cukup (punya ${points}, butuh ${pointsCost}).`,
        );
      }

      tx.update(userRef, {
        points: FieldValue.increment(-pointsCost),
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.set(
        userRef.collection('vouchers').doc(code),
        {
          code,
          value,
          minSpend: 0,
          status: 'aktif',
          pointsCost,
          claimedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      tx.set(db.collection('ledger').doc(), {
        userId: uid,
        type: 'points_redeem' as LedgerType,
        amount: -pointsCost,
        status: 'done',
        note: `Tukar ${pointsCost} poin → voucher Rp${value}`,
        at: FieldValue.serverTimestamp(),
      });
      tx.set(userRef.collection('pointsTx').doc(), {
        userId: uid,
        type: 'redeem',
        delta: -pointsCost,
        balanceAfter: points - pointsCost,
        code,
        at: FieldValue.serverTimestamp(),
      });
      tx.set(
        db.collection('notifications').doc(),
        NOTIF(uid, 'Voucher berhasil ditukar 🎟️', `Kode ${code} senilai Rp${value.toLocaleString('id-ID')}.`),
      );
    });

    const after = await userRef.get();
    return { ok: true, code, value, pointsLeft: Number(after.data()?.points ?? 0) };
  },
);

/**
 * Buat pesanan. Harga, ongkir, diskon, total, stok, escrow, dan poin
 * dihitung server — angka dari klien tidak dipercaya.
 */
export const placeOrder = onCall(
  async (
    request: CallableRequest<{
      orderId: string;
      items: OrderItem[];
      method: string;
      voucherCode?: string | null;
      address?: string | null;
    }>,
  ) => {
    const auth = request.auth;
    if (!auth) throw new HttpsError('unauthenticated', 'Harus login dulu.');

    const uid = auth.uid;
    const { orderId, items, method, voucherCode, address } = request.data ?? {};

    if (!orderId || !/^SL-[A-Z0-9]+$/.test(orderId)) {
      throw new HttpsError('invalid-argument', 'orderId tidak valid.');
    }
    if (!Array.isArray(items) || items.length === 0 || items.length > 50) {
      throw new HttpsError('invalid-argument', 'items harus 1–50 baris.');
    }
    for (const it of items) {
      if (typeof it?.productId !== 'string' || !it.productId) {
        throw new HttpsError('invalid-argument', 'productId wajib diisi.');
      }
      if (!Number.isInteger(it.qty) || it.qty < 1 || it.qty > 99) {
        throw new HttpsError('invalid-argument', 'qty harus 1–99.');
      }
    }

    const orderRef = db.collection('orders').doc(orderId);
    const userRef = db.collection('users').doc(uid);
    const configRef = db.collection('config').doc('store');

    const receipt = await db.runTransaction(async (tx) => {
      const prodRefs = items.map((it) => db.collection('products').doc(it.productId));
      const [prodSnaps, userSnap, configSnap, orderSnap] = await Promise.all([
        tx.getAll(...prodRefs),
        tx.get(userRef),
        tx.get(configRef),
        tx.get(orderRef),
      ]);

      if (orderSnap.exists) {
        throw new HttpsError('already-exists', `Pesanan ${orderId} sudah ada.`);
      }
      if (!userSnap.exists) throw new HttpsError('not-found', 'Profil user belum ada.');

      const cfg = configSnap.data() ?? {};
      const freeShippingMin = Number(cfg.freeShippingMin ?? 500000);
      const flatShipping = Number(cfg.flatShipping ?? 10000);
      const pointsPerRupiah = Math.max(1, Number(cfg.pointsPerRupiah ?? 10000));

      // ── harga & stok dari server ──
      const lines: {
        productId: string;
        name: string;
        emoji: string;
        price: number;
        qty: number;
      }[] = [];
      let subtotal = 0;

      prodSnaps.forEach((snap, i) => {
        const qty = items[i].qty;
        if (!snap.exists) {
          throw new HttpsError('not-found', `Produk ${items[i].productId} tidak ada.`);
        }
        const p = snap.data()!;
        if (p.active === false || p.isActive === false) {
          throw new HttpsError('failed-precondition', `${p.name} sedang tidak dijual.`);
        }
        const stock = Number(p.stock ?? 0);
        if (stock > 0 && stock < qty) {
          throw new HttpsError('failed-precondition', `Stok ${p.name} tinggal ${stock}.`);
        }
        const price = Number(p.price ?? 0);
        if (price <= 0) {
          throw new HttpsError('failed-precondition', `Harga ${p.name} belum diatur admin.`);
        }
        lines.push({
          productId: items[i].productId,
          name: String(p.name ?? ''),
          emoji: String(p.emoji ?? '🩴'),
          price,
          qty,
        });
        subtotal += price * qty;
      });

      // ── voucher (klaim pribadi atau kode promo katalog) ──
      let discount = 0;
      let claimRef: DocumentReference | null = null;
      let claimUses = 0; // pemakaian akun ini untuk kode tersebut
      let claimLimit = 1; // perUserLimit dari katalog (default 1)

      if (voucherCode) {
        const code = String(voucherCode).toUpperCase();
        const ownRef = userRef.collection('vouchers').doc(code);
        const catRef = db.collection('vouchers').doc(code);
        const [ownSnap, catSnap] = await Promise.all([
          tx.get(ownRef),
          tx.get(catRef),
        ]);
        const cat = catSnap.exists ? catSnap.data()! : null;

        // Kode katalog harus masih berlaku — termasuk untuk akun yang sudah
        // pernah klaim. Dulu cek `isActive` hanya di cabang "belum klaim",
        // jadi menonaktifkan voucher tidak menghentikan akun lama.
        if (cat && cat.isActive !== true) {
          throw new HttpsError(
            'failed-precondition',
            `Voucher ${code} sudah tidak berlaku.`,
          );
        }

        // Batas pemakaian per akun (field `perUserLimit` dulu hanya ditulis
        // saat seed dan tidak pernah dibaca). Kode hasil tukar poin
        // (POIN######) tidak ada di katalog → dianggap 1 kali seperti lama.
        claimLimit = Math.max(1, Number(cat?.perUserLimit ?? 1));

        if (ownSnap.exists) {
          const c = ownSnap.data()!;
          // Dokumen lama belum punya useCount: status 'terpakai' = 1 kali.
          claimUses = Number(c.useCount ?? (c.status === 'terpakai' ? 1 : 0));
          if (c.status !== 'aktif' || claimUses >= claimLimit) {
            throw new HttpsError(
              'failed-precondition',
              `Voucher ${code} sudah dipakai (batas ${claimLimit}x per akun).`,
            );
          }
          // Dokumen klaim lama hanya menyimpan hasil diskon, bukan definisi
          // voucher → jatuhkan ke katalog untuk minSpend & nilai.
          const minSpend = Number(c.minSpend ?? cat?.minSpend ?? 0);
          if (subtotal < minSpend) {
            throw new HttpsError(
              'failed-precondition',
              `Minimal belanja Rp${minSpend.toLocaleString('id-ID')} untuk ${code}.`,
            );
          }
          discount = Math.min(Number(cat?.value ?? c.value ?? 0), subtotal);
        } else {
          if (!cat) {
            throw new HttpsError('not-found', `Voucher ${code} tidak dikenal.`);
          }
          const minSpend = Number(cat.minSpend ?? 0);
          if (subtotal < minSpend) {
            throw new HttpsError(
              'failed-precondition',
              `Belanja belum mencapai minimum ${code}.`,
            );
          }
          discount = Math.min(Number(cat.value ?? 0), subtotal);
        }
        claimRef = ownRef;
      }

      const shipping = subtotal >= freeShippingMin ? 0 : flatShipping;
      const total = Math.max(0, subtotal - discount + shipping);
      const createdAt = new Date().toISOString();

      tx.set(orderRef, {
        id: orderId,
        userId: uid,
        method: String(method ?? 'GoPay'),
        items: lines,
        subtotal,
        discount,
        shipping,
        total,
        voucherCode: voucherCode ? String(voucherCode).toUpperCase() : null,
        address: address ?? null,
        status: 'Menunggu Pembayaran',
        rating: 0,
        escrowReleased: false,
        escrowRefunded: false,
        pointsAwarded: false,
        createdAt,
        createdAtTs: FieldValue.serverTimestamp(),
        statusHistory: [{ status: 'Menunggu Pembayaran', at: createdAt, by: 'system' }],
      });

      // ── stok ──
      lines.forEach((l, i) => {
        tx.update(prodRefs[i], { stock: FieldValue.increment(-l.qty) });
      });

      // ── uang ditahan (escrow) ──
      tx.set(db.collection('ledger').doc(), {
        userId: uid,
        orderId,
        type: 'escrow_hold' as LedgerType,
        amount: total,
        status: 'held',
        note: `Dana pesanan ${orderId} ditahan sampai selesai`,
        at: FieldValue.serverTimestamp(),
      });

      if (claimRef) {
        const usedNow = claimUses + 1;
        tx.set(
          claimRef,
          {
            code: String(voucherCode).toUpperCase(),
            value: discount,
            // Kalau batas kredit tercapai, 'terpakai' mengunci pemakaian
            // berikutnya; kalau masih ada sisa (perUserLimit > 1), tetap
            // 'aktif' dan dihitung lewat useCount.
            status: usedNow >= claimLimit ? 'terpakai' : 'aktif',
            useCount: usedNow,
            orderId,
            usedAt: FieldValue.serverTimestamp(),
          },
          { merge: true },
        );
      }

      tx.set(
        db.collection('notifications').doc(),
        NOTIF(
          uid,
          'Pesanan dibuat 🛍️',
          `${orderId} • Rp${total.toLocaleString('id-ID')} via ${String(method ?? '-')}. Selesaikan pembayaran sebelum kedaluwarsa.`,
          orderId,
        ),
      );

      return { subtotal, discount, shipping, total, earnedPoints: Math.floor(total / pointsPerRupiah) };
    });

    return { ok: true, orderId, ...receipt };
  },
);

/**
 * Ubah status pesanan + efek sampingnya (lepaskan escrow, kembalikan dana,
 * kasih poin, pulihkan stok, kirim notifikasi). Idempoten: efek uang hanya
 * sekali per pesanan (dijaga flag di dokumen order).
 */
export const setOrderStatus = onCall(
  async (
    request: CallableRequest<{
      orderId: string;
      status: string;
      resi?: string | null;
      courier?: string | null;
      note?: string | null;
    }>,
  ) => {
    const auth = request.auth;
    if (!auth) throw new HttpsError('unauthenticated', 'Harus login dulu.');

    const { orderId, status, resi, courier, note } = request.data ?? {};
    if (!orderId || !status) {
      throw new HttpsError('invalid-argument', 'orderId & status wajib diisi.');
    }

    const uid = auth.uid;
    const callerRole = (auth.token.role as string | undefined) ?? 'customer';
    const callerEmail = (auth.token.email as string | undefined)?.toLowerCase() ?? '';
    const claimAdmin =
      callerRole === 'admin' ||
      (auth.token.email_verified === true && BOOTSTRAP_ADMIN_EMAILS.includes(callerEmail));

    const orderRef = db.collection('orders').doc(orderId);
    const configRef = db.collection('config').doc('store');
    const callerRef = db.collection('users').doc(uid);

    const out = await db.runTransaction(async (tx) => {
      const [orderSnap, configSnap, callerSnap] = await Promise.all([
        tx.get(orderRef),
        tx.get(configRef),
        tx.get(callerRef),
      ]);
      if (!orderSnap.exists) throw new HttpsError('not-found', `Pesanan ${orderId} tidak ada.`);

      // Admin = punya custom claim, ATAU dokumen profilnya berrole admin
      // (dokumen ini server-only untuk field `role`, lihat firestore.rules).
      // Cadangan untuk emulator, di mana email belum terverifikasi.
      const isAdmin = claimAdmin || callerSnap.data()?.role === 'admin';

      const o = orderSnap.data()!;
      const owner = o.userId === uid;
      if (!owner && !isAdmin) {
        throw new HttpsError('permission-denied', 'Bukan pesanan Anda.');
      }

      const from = String(o.status ?? '');
      if (from === status) {
        return { ok: true, status, noop: true };
      }
      if (!isAdmin) {
        const allowed = OWNER_TRANSITIONS[status] ?? [];
        if (!allowed.includes(from)) {
          throw new HttpsError(
            'failed-precondition',
            `Pelanggan tidak boleh mengubah ${from} → ${status}.`,
          );
        }
      }

      const now = new Date().toISOString();
      const patch: Record<string, unknown> = {
        status,
        statusHistory: FieldValue.arrayUnion({ status, at: now, by: isAdmin ? 'admin' : 'customer' }),
        updatedAt: FieldValue.serverTimestamp(),
      };
      if (resi != null) patch.resi = resi;
      if (courier != null) patch.courier = courier;

      const pointsPerRupiah = Math.max(1, Number(configSnap.data()?.pointsPerRupiah ?? 10000));
      const total = Number(o.total ?? 0);
      const sideEffects: string[] = [];
      let earnedPoints = Number(o.earnedPoints ?? 0);

      // ── Selesai: escrow dilepas ke penjual + poin masuk ke pembeli ──
      if (status === 'Selesai' && o.escrowReleased !== true) {
        tx.set(db.collection('ledger').doc(), {
          userId: o.userId,
          orderId,
          type: 'escrow_release' as LedgerType,
          amount: total,
          status: 'released',
          note: `Dana pesanan ${orderId} diteruskan ke penjual`,
          at: FieldValue.serverTimestamp(),
        });
        earnedPoints = Math.floor(total / pointsPerRupiah);
        tx.set(
          db.collection('users').doc(o.userId as string),
          {
            points: FieldValue.increment(earnedPoints),
            earned: FieldValue.increment(earnedPoints),
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true },
        );
        tx.set(db.collection('ledger').doc(), {
          userId: o.userId,
          orderId,
          type: 'points_earn' as LedgerType,
          amount: earnedPoints,
          status: 'done',
          note: `Poin belanja dari ${orderId}`,
          at: FieldValue.serverTimestamp(),
        });
        tx.set(db.collection('users').doc(o.userId as string).collection('pointsTx').doc(), {
          userId: o.userId,
          type: 'earn',
          delta: earnedPoints,
          orderId,
          at: FieldValue.serverTimestamp(),
        });
        patch.escrowReleased = true;
        patch.pointsAwarded = true;
        patch.earnedPoints = earnedPoints;
        sideEffects.push('escrow_release', 'points_earn');
      }

      // ── Refund / batal: dana dikembalikan + stok pulih ──
      if ((status === 'Refund' || status === 'Dibatalkan') && o.escrowRefunded !== true) {
        tx.set(db.collection('ledger').doc(), {
          userId: o.userId,
          orderId,
          type: 'escrow_refund' as LedgerType,
          amount: total,
          status: 'refunded',
          note: `Dana pesanan ${orderId} dikembalikan`,
          at: FieldValue.serverTimestamp(),
        });
        const lines = (o.items as { productId: string; qty: number }[] | undefined) ?? [];
        for (const l of lines) {
          tx.update(db.collection('products').doc(l.productId), {
            stock: FieldValue.increment(Number(l.qty ?? 1)),
          });
        }
        patch.escrowRefunded = true;
        sideEffects.push('escrow_refund', 'stock_restore');
      }

      tx.update(orderRef, patch);
      tx.set(
        db.collection('notifications').doc(),
        NOTIF(
          o.userId as string,
          `Pesanan ${orderId}: ${status}`,
          note ?? `Status pesanan Anda berubah menjadi "${status}".`,
          orderId,
        ),
      );

      return { ok: true, from, status, sideEffects, earnedPoints };
    });

    return out;
  },
);

/**
 * Ringkasan dompet (poin & escrow) dihitung server dari ledger + profil.
 * Klien tidak perlu menjumlahkan sendiri, jadi angkanya tidak bisa dipalsukan.
 */
export const getWallet = onCall(async (request: CallableRequest) => {
  const auth = request.auth;
  if (!auth) throw new HttpsError('unauthenticated', 'Harus login dulu.');
  const uid = auth.uid;

  const [userSnap, ledgerSnap] = await Promise.all([
    db.collection('users').doc(uid).get(),
    db.collection('ledger').where('userId', '==', uid).get(),
  ]);

  let escrow = 0;
  let refunded = 0;
  let paidSeller = 0;
  const holds: { orderId: string; amount: number }[] = [];
  ledgerSnap.forEach((d) => {
    const e = d.data();
    const amount = Number(e.amount ?? 0);
    if (e.type === 'escrow_hold' && e.status === 'held') {
      holds.push({ orderId: String(e.orderId ?? ''), amount });
    }
    if (e.type === 'escrow_refund') refunded += amount;
    if (e.type === 'escrow_release') paidSeller += amount;
  });

  // Escrow yang masih ditahan = pesanan yang BELUM selesai/refund. Ledger
  // bersifat append-only, jadi status terkini dibaca dari dokumen ordernya
  // (kalau tidak, dana yang sudah dilepas tetap ikut terhitung "ditahan").
  const orderIds = [...new Set(holds.map((h) => h.orderId).filter(Boolean))];
  const orders = await Promise.all(
    orderIds.map((id) => db.collection('orders').doc(id).get()),
  );
  const settled = new Set(
    orders
      .filter((s) => {
        const o = s.data();
        return s.exists && (o?.escrowReleased === true || o?.escrowRefunded === true);
      })
      .map((s) => s.id),
  );
  for (const h of holds) {
    if (!settled.has(h.orderId)) escrow += h.amount;
  }

  return {
    points: Number(userSnap.data()?.points ?? 0),
    earned: Number(userSnap.data()?.earned ?? 0),
    escrow,
    refunded,
    paidSeller,
  };
});
