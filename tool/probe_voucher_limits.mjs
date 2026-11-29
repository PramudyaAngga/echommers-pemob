/**
 * Probe logika voucher BARU di `placeOrder`:
 *   1. kode katalog yang sudah dinonaktifkan DITOLAK juga untuk akun yang
 *      sudah pernah klaim (dulu `isActive` hanya dicek saat klaim pertama);
 *   2. `perUserLimit` benar-benar dihitung (dulu field-nya ditulis saat seed
 *      tapi tidak pernah dibaca);
 *   3. dengan sisa kuota, pemakaian berikutnya masih boleh.
 *
 * Jalankan (emulator `--only auth,firestore,functions` sudah hidup):
 *   node tool/probe_voucher_limits.mjs
 *
 * Semua data uji dibersihkan di akhir (voucher, salinan user, order, stok).
 */
const PROJECT = 'pemob-61501';
const DB = `http://127.0.0.1:8090/v1/projects/${PROJECT}/databases/(default)/documents`;
const AUTH = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const FN = `http://127.0.0.1:5001/${PROJECT}/asia-southeast2`;
const OWNER = { Authorization: 'Bearer owner' };

let pass = 0;
const failures = [];
const ok = (name, cond, extra = '') => {
  if (cond) {
    pass++;
    console.log(`  ✓ ${name}`);
  } else {
    failures.push(name);
    console.log(`  ✗ ${name} ${extra}`);
  }
};

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function fsSet(path, fields) {
  const r = await fetch(`${DB}/${path}`, {
    method: 'PATCH',
    headers: { 'Content-Type': 'application/json', ...OWNER },
    body: JSON.stringify({ fields }),
  });
  if (!r.ok) throw new Error(`fsSet ${path}: ${r.status} ${await r.text()}`);
}
async function fsDel(path) {
  await fetch(`${DB}/${path}`, { method: 'DELETE', headers: OWNER });
}
/// PATCH Firestore MENGGANTI seluruh dokumen (bukan merge) → stok harus
/// dikembalikan dengan menulis ulang SEMUA field, bukan cuma `stock`.
async function fsSetStockKeepingFields(path, stock) {
  const r = await fetch(`${DB}/${path}`, { headers: OWNER });
  if (!r.ok) return;
  const raw = (await r.json()).fields ?? {};
  raw.stock = { integerValue: String(stock) };
  await fetch(`${DB}/${path}`, {
    method: 'PATCH',
    headers: { 'Content-Type': 'application/json', ...OWNER },
    body: JSON.stringify({ fields: raw }),
  });
}
async function fsGet(path) {
  const r = await fetch(`${DB}/${path}`, { headers: OWNER });
  if (!r.ok) return null;
  const j = await r.json();
  const out = {};
  for (const [k, v] of Object.entries(j.fields ?? {})) {
    out[k] = Object.values(v)[0];
  }
  return out;
}
async function signUp(email) {
  const r = await fetch(`${AUTH}/accounts:signUp?key=fake-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password: 'rahasia123', returnSecureToken: true }),
  });
  const j = await r.json();
  if (!j.idToken) throw new Error(`signUp gagal: ${JSON.stringify(j)}`);
  return { uid: j.localId, token: j.idToken };
}
async function call(name, token, data) {
  const r = await fetch(`${FN}/${name}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
    body: JSON.stringify({ data }),
  });
  const j = await r.json().catch(() => ({}));
  return {
    ok: r.status === 200 && !j.error,
    result: j.result,
    message: j.error?.message ?? JSON.stringify(j),
  };
}

const s = (v) => ({ integerValue: String(v) });
const b = (v) => ({ booleanValue: v });
const str = (v) => ({ stringValue: v });

const createdOrders = [];
const createdDocs = [];

async function main() {
  const stamp = Date.now();
  const user = await signUp(`uji-voucher-${stamp}@contoh.test`);
  createdDocs.push(`users/${user.uid}`);
  await sleep(600);
  await fsSet(`users/${user.uid}`, {
    uid: str(user.uid),
    email: str(`uji-voucher-${stamp}@contoh.test`),
    role: str('customer'),
    points: s(0),
    earned: s(0),
  });

  const stokAwal = (await fsGet('products/5'))?.stock ?? 0;

  // ── 1. voucher dinonaktifkan, tapi akun sudah punya salinan aktif ──
  console.log('1. isActive dicek untuk pemilik lama');
  await fsSet('vouchers/UJINAKTIF', {
    code: str('UJINAKTIF'), type: str('fixed'), value: s(5000),
    minSpend: s(0), perUserLimit: s(1), isActive: b(false),
  });
  createdDocs.push('vouchers/UJINAKTIF');
  await fsSet(`users/${user.uid}/vouchers/UJINAKTIF`, {
    code: str('UJINAKTIF'), value: s(5000), status: str('aktif'),
  });
  createdDocs.push(`users/${user.uid}/vouchers/UJINAKTIF`);

  const r1 = await call('placeOrder', user.token, {
    orderId: `SL-VOFF${stamp.toString(36).toUpperCase()}`,
    items: [{ productId: '5', qty: 1 }],
    method: 'GoPay',
    address: 'Jl. Uji Voucher',
    voucherCode: 'UJINAKTIF',
  });
  ok('voucher nonaktif DITOLAK meski sudah diklaim',
    !r1.ok && r1.message.includes('sudah tidak berlaku'), r1.message);

  // ── 2. perUserLimit sudah terpakai penuh ──
  console.log('\n2. perUserLimit dihitung');
  await fsSet('vouchers/UJIBATAS', {
    code: str('UJIBATAS'), type: str('fixed'), value: s(5000),
    minSpend: s(0), perUserLimit: s(1), isActive: b(true),
  });
  createdDocs.push('vouchers/UJIBATAS');
  await fsSet(`users/${user.uid}/vouchers/UJIBATAS`, {
    code: str('UJIBATAS'), value: s(5000), status: str('aktif'), useCount: s(1),
  });
  createdDocs.push(`users/${user.uid}/vouchers/UJIBATAS`);

  const r2 = await call('placeOrder', user.token, {
    orderId: `SL-VLIM${stamp.toString(36).toUpperCase()}`,
    items: [{ productId: '5', qty: 1 }],
    method: 'GoPay',
    address: 'Jl. Uji Voucher',
    voucherCode: 'UJIBATAS',
  });
  ok('kuota 1x sudah habis → DITOLAK',
    !r2.ok && r2.message.includes('sudah dipakai'), r2.message);

  // ── 3. masih ada sisa kuota → boleh dipakai ──
  console.log('\n3. sisa kuota dipakai, lalu terkunci');
  await fsSet('vouchers/UJISISA', {
    code: str('UJISISA'), type: str('fixed'), value: s(5000),
    minSpend: s(0), perUserLimit: s(2), isActive: b(true),
  });
  createdDocs.push('vouchers/UJISISA');
  await fsSet(`users/${user.uid}/vouchers/UJISISA`, {
    code: str('UJISISA'), value: s(5000), status: str('aktif'), useCount: s(1),
  });
  createdDocs.push(`users/${user.uid}/vouchers/UJISISA`);

  const orderId = `SL-SISA${stamp.toString(36).toUpperCase()}`;
  const r3 = await call('placeOrder', user.token, {
    orderId,
    items: [{ productId: '5', qty: 1 }],
    method: 'GoPay',
    address: 'Jl. Uji Voucher',
    voucherCode: 'UJISISA',
  });
  ok('batas 2x, baru dipakai 1x → BOLEH', r3.ok, r3.message);
  if (r3.ok) createdOrders.push(orderId);

  const copy = await fsGet(`users/${user.uid}/vouchers/UJISISA`);
  // REST mengembalikan integerValue sebagai string → bandingkan sebagai angka.
  ok('useCount naik jadi 2 & status terkunci terpakai',
    Number(copy?.useCount) === 2 && copy?.status === 'terpakai',
    JSON.stringify(copy));

  // ── pembersihan ──
  for (const id of createdOrders) {
    const o = await fsGet(`orders/${id}`);
    if (o) {
      await fsSetStockKeepingFields('products/5', stokAwal); // stok dikembalikan
      await fsDel(`orders/${id}`);
    }
  }
  for (const d of createdDocs) await fsDel(d);
  for (const d of createdDocs) {
    if (d.startsWith('users/')) await fsDel(d);
  }
  await fsDel(`users/${user.uid}`);

  console.log(`\n${pass} cek lolos, ${failures.length} gagal`);
  if (failures.length) {
    console.log('GAGAL:', failures.join(' | '));
    process.exit(1);
  }
}

main().catch((e) => {
  console.error('probe gagal:', e);
  process.exit(1);
});
