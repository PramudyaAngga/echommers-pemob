#!/usr/bin/env node
/**
 * Cek semua query yang dipakai aplikasi (AppState.attach) terhadap emulator.
 *
 * Tujuannya: memastikan tidak ada stream yang ditolak rules — karena satu
 * stream gagal saja akan memunculkan banner "Data server belum tersambung".
 *
 * Pakai:
 *   node tool/probe_queries.mjs
 *
 * Query berfilter dikirim lewat `:runQuery` (structuredQuery) supaya
 * validasi rules-nya sama seperti SDK Flutter, bukan lewat `?where=`
 * yang tidak didukung Firestore REST.
 */
const PROJECT = process.env.GCLOUD_PROJECT ?? 'pemob-61501';
const FS = process.env.FIRESTORE_EMULATOR_PORT ?? 8090;
const AUTH = process.env.FIREBASE_AUTH_EMULATOR_PORT ?? 9099;
const ROOT = `http://127.0.0.1:${FS}/v1/projects/${PROJECT}/databases/(default)/documents`;
const AUTH_BASE = `http://127.0.0.1:${AUTH}/identitytoolkit.googleapis.com/v1`;

async function signUp() {
  const email = `probe_${Date.now()}@contoh.test`;
  const res = await fetch(`${AUTH_BASE}/accounts:signUp?key=fake-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password: 'rahasia123', returnSecureToken: true }),
  });
  if (!res.ok) throw new Error(`signUp gagal ${res.status}`);
  return res.json();
}

const { idToken, localId } = await signUp();

const eq = (field, value) => ({
  fieldFilter: {
    field: { fieldPath: field },
    op: 'EQUAL',
    value: { stringValue: value },
  },
});

async function runQuery(parent, collectionId, filter, limit = null) {
  const body = {
    structuredQuery: {
      from: [{ collectionId }],
      ...(filter ? { where: filter } : {}),
      ...(limit ? { limit } : {}),
    },
  };
  const url = parent ? `${ROOT}/${parent}:runQuery` : `${ROOT}:runQuery`;
  const res = await fetch(url, {
    method: 'POST',
    headers: { Authorization: `Bearer ${idToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  return res;
}

const checks = [
  ['katalog products (tanpa filter)', () => runQuery(null, 'products', null)],
  ['pesanan saya (userId == uid)', () => runQuery(null, 'orders', eq('userId', localId))],
  ['notifikasi saya (userId == uid)', () => runQuery(null, 'notifications', eq('userId', localId), 50)],
  ['alamat saya', () => runQuery(`users/${localId}`, 'addresses', null)],
  ['keranjang saya', () => runQuery(`users/${localId}`, 'cart', null)],
  ['wishlist saya', () => runQuery(`users/${localId}`, 'wishlist', eq('productId', '1'))],
  // Dua ini SENGAJA 403: dokumen chat belum dibuat, jadi rules menolak
  // (bukan error — app harus bikin dokumen chat dulu, lihat bagian bawah).
  ['pesan chat Penjual (parent belum ada → 403 sesuai aturan)', () => runQuery(`chats/${localId}_Penjual`, 'messages', null), 403],
  ['pesan chat Admin (parent belum ada → 403 sesuai aturan)', () => runQuery(`chats/${localId}_Admin`, 'messages', null), 403],
];

const docs = [
  ['profil sendiri', `users/${localId}`],
  ['config/store', 'config/store'],
  ['prefs/settings (belum ada = 404, wajar)', `users/${localId}/prefs/settings`],
];

let bad = 0;
for (const [name, fn, expect] of checks) {
  const res = await fn();
  const want = expect ?? 200;
  const ok = res.status === want;
  if (!ok) {
    bad++;
    const body = await res.text();
    try {
      console.log(`✘ ${name} → HTTP ${res.status} (harap ${want}) ${JSON.parse(body).error?.status ?? ''}`);
      continue;
    } catch {
      /* lanjut ke log ringkas di bawah */
    }
  }
  console.log(`${ok ? '✔' : '✘'} ${name} → HTTP ${res.status}`);
}
for (const [name, path] of docs) {
  const res = await fetch(`${ROOT}/${path}`, {
    headers: { Authorization: `Bearer ${idToken}` },
  });
  const ok = res.ok || res.status === 404;
  if (!ok) bad++;
  console.log(`${ok ? '✔' : '✘'} ${name} → HTTP ${res.status}`);
}

// ── Jalur perbaikan: buat dokumen chat dulu (seperti ChatRepository.ensureRoom),
//    lalu query pesan harus lolos. Ini yang dipakai app saat login.
console.log('\n— setelah dokumen chat dibuat (ensureRoom) —');
for (const room of ['Penjual', 'Admin']) {
  const chatId = `${localId}_${room}`;
  const put = await fetch(`${ROOT}/chats/${chatId}`, {
    method: 'PATCH',
    headers: { Authorization: `Bearer ${idToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      fields: {
        userId: { stringValue: localId },
        room: { stringValue: room },
        updatedAt: { stringValue: new Date().toISOString() },
      },
    }),
  });
  const q = await runQuery(`chats/${chatId}`, 'messages', null);
  const ok = put.ok && q.ok;
  if (!ok) bad++;
  console.log(
    `${ok ? '✔' : '✘'} chat ${room}: buat dok ${put.status} + baca pesan ${q.status}`,
  );
}

console.log(`\n${bad === 0 ? 'semua query lolos' : `${bad} cek DITOLAK`}`);
process.exit(bad ? 1 : 0);