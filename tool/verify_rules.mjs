#!/usr/bin/env node
/**
 * Uji cepat security rules Firestore di emulator.
 *
 * Pakai (emulator harus sudah jalan):
 *   node tool/verify_rules.mjs
 *
 * Yang diuji:
 *   1. produk bisa dibaca tanpa login, tapi tidak bisa ditulis
 *   2. user bisa melengkapi profilnya sendiri, tapi TIDAK bisa menyentuh
 *      role/points/ledger (field hak server)
 *   3. user TIDAK bisa menaikkan role/poin sendiri
 *   4. user bisa baca/tulis cart & prefs miliknya
 *   5. user TIDAK bisa menyentuh cart user lain
 *   6. pesanan TIDAK bisa dibuat/diubah dari klien — hanya Functions
 *      `placeOrder` / `setOrderStatus` yang boleh (harga & escrow dari server)
 *   7. user lain tidak bisa membaca/mengubah pesanan kita
 */
const PROJECT = process.env.GCLOUD_PROJECT ?? 'pemob-61501';
const FS = process.env.FIRESTORE_EMULATOR_PORT ?? 8090;
const AUTH = process.env.FIREBASE_AUTH_EMULATOR_PORT ?? 9099;
const BASE = `http://127.0.0.1:${FS}/v1/projects/${PROJECT}/databases/(default)/documents`;
const AUTH_BASE = `http://127.0.0.1:${AUTH}/identitytoolkit.googleapis.com/v1`;

const val = (v) => {
  if (typeof v === 'string') return { stringValue: v };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number')
    return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(val) } };
  if (v && typeof v === 'object')
    return {
      mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, val(x)])) },
    };
  return { nullValue: null };
};
const fields = (o) => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, val(v)]));

let token = null;
async function req(method, path, body, { auth = true, base = BASE, owner = false, mask = null } = {}) {
  const headers = { 'Content-Type': 'application/json' };
  if (owner) headers.Authorization = 'Bearer owner'; // peran server (Functions)
  else if (auth && token) headers.Authorization = `Bearer ${token}`;
  // PENTING: PATCH di Firestore REST TANPA updateMask mengganti SELURUH
  // dokumen (field lain dianggap dihapus) — rules akan menolaknya karena
  // `affectedKeys` ikut memuat field yang hilang. Selalu kirim mask.
  const qs = mask ? `?${mask.map((f) => `updateMask.fieldPaths=${f}`).join('&')}` : '';
  const res = await fetch(`${base}/${path}${qs}`, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  return res.status;
}

const results = [];
function check(name, actual, expected) {
  const ok = Array.isArray(expected) ? expected.includes(actual) : actual === expected;
  results.push({ ok, name, actual, expected });
  console.log(`${ok ? '✔' : '✘'} ${name} (HTTP ${actual}, harap ${expected})`);
}

// — persiapan: bikin 2 akun uji —
async function signUp(tag) {
  const email = `uji_${tag}_${Date.now()}@contoh.test`;
  const res = await fetch(`${AUTH_BASE}/accounts:signUp?key=fake-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password: 'rahasia123', returnSecureToken: true }),
  });
  if (!res.ok) throw new Error(`signUp gagal: ${res.status} ${await res.text()}`);
  return res.json(); // { idToken, localId, ... }
}

const alice = await signUp('alice');
const bob = await signUp('bob');

// Trigger `onUserCreated` membuat dokumen users/{uid} (role customer). Emulator
// yang baru dingin butuh beberapa detik untuk memuat Functions, jadi TUNGGU
// sampai dokumennya benar-benar ada — tidur tetap 2 detik pernah bikin cek
// profil gagal (403/404) hanya karena balapan.
async function waitProfile(uid, tries = 25) {
  for (let i = 0; i < tries; i++) {
    if ((await req('GET', `users/${uid}`, null, { owner: true })) === 200) return true;
    await new Promise((r) => setTimeout(r, 700));
  }
  return false;
}
await waitProfile(alice.localId);
await waitProfile(bob.localId);

// 1. produk tanpa login
token = null;
check('produk dibaca tanpa login', await req('GET', 'products/1', null, { auth: false }), 200);
check(
  'produk ditulis tanpa login DITOLAK',
  await req('PATCH', 'products/1', { fields: fields({ name: 'Hack' }) }, { auth: false }),
  [401, 403],
);

// 2 & 3. profil sendiri
token = alice.idToken;
check(
  'lengkapi profil sendiri (nama + email)',
  await req('PATCH', `users/${alice.localId}`, {
    fields: fields({ name: 'Alice', email: alice.email, lastLoginAt: new Date().toISOString() }),
  }, { mask: ['name', 'email', 'lastLoginAt'] }),
  200,
);
check(
  'tulis points sendiri DITOLAK',
  await req('PATCH', `users/${alice.localId}`, { fields: fields({ points: 999 }) }, { mask: ['points'] }),
  [403],
);
check(
  'naikkan role jadi admin DITOLAK',
  await req('PATCH', `users/${alice.localId}`, { fields: fields({ role: 'admin' }) }, { mask: ['role'] }),
  [403],
);
check(
  'tulis ledger sendiri DITOLAK',
  await req('PATCH', 'ledger/hack', {
    fields: fields({ userId: alice.localId, type: 'escrow_release', amount: 999999 }),
  }),
  [403],
);
check('baca ledger orang lain DITOLAK', await req('GET', 'ledger/apa-saja'), [403, 404]);

// 4. cart & prefs milik sendiri
check(
  'tulis cart sendiri',
  await req('PATCH', `users/${alice.localId}/cart/item1`, {
    fields: fields({ productId: '1', name: 'Cloud Marshmallow Slide', price: 350000, qty: 1 }),
  }),
  200,
);
check('baca cart sendiri', await req('GET', `users/${alice.localId}/cart/item1`), 200);
check(
  'tulis prefs sendiri',
  await req('PATCH', `users/${alice.localId}/prefs/settings`, {
    fields: fields({ payPref: 'GoPay', linked: ['GoPay'], notifOrder: true }),
  }),
  200,
);

// 5. cart user lain
check(
  'tulis cart user LAIN ditolak',
  await req('PATCH', `users/${bob.localId}/cart/item1`, {
    fields: fields({ productId: '1' }),
  }),
  [403],
);
check('baca profil user lain ditolak', await req('GET', `users/${bob.localId}`), [403]);

// 6. pesanan: dibuat server, klien hanya boleh melengkapi data pesanannya
const orderId = `SL-UJI-${Date.now() % 100000}`;
const orderDoc = {
  id: orderId,
  userId: alice.localId,
  method: 'GoPay',
  subtotal: 350000,
  total: 360000,
  status: 'Menunggu Pembayaran',
  rating: 0,
  escrowReleased: false,
  escrowRefunded: false,
  items: [{ productId: '1', name: 'Cloud Marshmallow Slide', price: 350000, qty: 1 }],
  createdAt: new Date().toISOString(),
};

// Dokumen pesanan dibuat Functions (di sini disimulasikan dengan akses owner).
check(
  'server (Functions) bikin order',
  await req('PATCH', `orders/${orderId}`, { fields: fields(orderDoc) }, { owner: true }),
  200,
);
check('baca order sendiri', await req('GET', `orders/${orderId}`), 200);
check(
  'bikin order langsung dari klien DITOLAK',
  await req('PATCH', 'orders/SL-HACK-1', {
    fields: fields({ ...orderDoc, id: 'SL-HACK-1' }),
  }),
  [403],
);
check(
  'ubah status pesanan dari klien DITOLAK',
  await req('PATCH', `orders/${orderId}`, { fields: fields({ status: 'Selesai' }) }, { mask: ['status'] }),
  [403],
);
check(
  'ubah total pesanan dari klien DITOLAK',
  await req('PATCH', `orders/${orderId}`, { fields: fields({ total: 1 }) }, { mask: ['total'] }),
  [403],
);
check(
  'isi bukti bayar sendiri DIIZINKAN',
  await req('PATCH', `orders/${orderId}`, {
    fields: fields({ payProof: 'C:/bukti/bayar.jpg' }),
  }, { mask: ['payProof'] }),
  200,
);

// 7. pesanan orang lain
token = bob.idToken;
check('baca order milik user lain DITOLAK', await req('GET', `orders/${orderId}`), [403]);
check(
  'ubah status order orang lain DITOLAK',
  await req('PATCH', `orders/${orderId}`, { fields: fields({ status: 'Refund' }) }, { mask: ['status'] }),
  [403],
);
check(
  'bikin order atas nama orang lain DITOLAK',
  await req('PATCH', 'orders/SL-UJI2', {
    fields: fields({ ...orderDoc, id: 'SL-UJI2', userId: bob.localId }),
  }),
  [403],
);

// 8. admin lewat role di dokumen profil (jalur `node tool/make_admin.mjs`)
//    Field role server-only, jadi admin "dipromosikan" dari sini = peran server.
await req('PATCH', `users/${bob.localId}`, { fields: fields({ role: 'admin' }) }, { owner: true });
token = bob.idToken;
check('admin profil: baca order orang lain DIIZINKAN', await req('GET', `orders/${orderId}`), 200);
check('admin profil: baca DAFTAR semua pesanan DIIZINKAN', await req('GET', 'orders'), 200);
check('admin profil: baca profil user lain DIIZINKAN', await req('GET', `users/${alice.localId}`), 200);
await req('PATCH', `users/${bob.localId}`, { fields: fields({ role: 'customer' }) }, { owner: true });
check(
  'role dicabut → baca order orang lain DITOLAK lagi',
  await req('GET', `orders/${orderId}`),
  [403],
);

const failed = results.filter((r) => !r.ok);
console.log(
  `\n${results.length - failed.length}/${results.length} cek lolos` +
    (failed.length ? ` — GAGAL: ${failed.map((f) => f.name).join(', ')}` : ''),
);
process.exit(failed.length ? 1 : 0);