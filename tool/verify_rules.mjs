#!/usr/bin/env node
/**
 * Uji cepat security rules Firestore di emulator.
 *
 * Pakai (emulator harus sudah jalan):
 *   node tool/verify_rules.mjs
 *
 * Yang diuji:
 *   1. produk bisa dibaca tanpa login, tapi tidak bisa ditulis
 *   2. user bisa bikin profilnya sendiri (role customer, poin 0)
 *   3. user TIDAK bisa menaikkan role/poin sendiri
 *   4. user bisa baca/tulis cart & prefs miliknya
 *   5. user TIDAK bisa menyentuh cart user lain
 *   6. user bisa membuat order untuk dirinya sendiri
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
async function req(method, path, body, { auth = true, base = BASE } = {}) {
  const headers = { 'Content-Type': 'application/json' };
  if (auth && token) headers.Authorization = `Bearer ${token}`;
  const res = await fetch(`${base}/${path}`, {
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
  'bikin profil sendiri (customer, 0 poin)',
  await req('PATCH', `users/${alice.localId}`, {
    fields: fields({
      name: 'Alice',
      email: alice.email,
      role: 'customer',
      points: 0,
      earned: 0,
      isActive: true,
    }),
  }),
  200,
);
check(
  'naikkan role jadi admin DITOLAK',
  await req('PATCH', `users/${alice.localId}`, { fields: fields({ role: 'admin' }) }),
  [403],
);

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

// 6. order milik sendiri
const orderId = `SL-UJI-${Date.now() % 100000}`;
check(
  'bikin order sendiri',
  await req('PATCH', `orders/${orderId}`, {
    fields: fields({
      id: orderId,
      userId: alice.localId,
      method: 'Transfer ke Admin',
      total: 350000,
      status: 'Menunggu Pembayaran',
      rating: 0,
      items: [{ productId: '1', name: 'Cloud Magnetic Slide', price: 350000, qty: 1 }],
      createdAt: new Date().toISOString(),
    }),
  }),
  200,
);
check('baca order sendiri', await req('GET', `orders/${orderId}`), 200);

// 7. order untuk orang lain
const orderId2 = `SL-UJI2-${Date.now() % 100000}`;
check(
  'bikin order atas nama orang lain DITOLAK',
  await req('PATCH', `orders/${orderId2}`, {
    fields: fields({
      id: orderId2,
      userId: bob.localId,
      method: 'GoPay',
      total: 1000,
      status: 'Menunggu Pembayaran',
      items: [],
      createdAt: new Date().toISOString(),
    }),
  }),
  [403],
);

const failed = results.filter((r) => !r.ok);
console.log(
  `\n${results.length - failed.length}/${results.length} cek lolos` +
    (failed.length ? ` — GAGAL: ${failed.map((f) => f.name).join(', ')}` : ''),
);
process.exit(failed.length ? 1 : 0);