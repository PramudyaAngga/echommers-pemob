/**
 * Verifikasi Fase 2 — transaksi server-authoritative.
 *
 * Menguji Functions lewat emulator: placeOrder, claimVoucher, setOrderStatus,
 * getWallet. Yang dicek bukan cuma "tidak error", tapi juga efek sampingnya:
 * stok berkurang, escrow dicatat, poin masuk/keluar, dan notifikasi dibuat.
 *
 * Jalankan (emulator `--only auth,firestore,functions` sudah hidup):
 *   node tool/verify_functions.mjs
 */
const PROJECT = 'pemob-61501';
const DB = `http://127.0.0.1:8090/v1/projects/${PROJECT}/databases/(default)/documents`;
const AUTH = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const FN = `http://127.0.0.1:5001/${PROJECT}/asia-southeast2`;

const OWNER = { Authorization: 'Bearer owner' };
let pass = 0;
const failures = [];

function ok(name, cond, extra = '') {
  if (cond) {
    pass++;
    console.log(`  ✓ ${name}`);
  } else {
    failures.push(name);
    console.log(`  ✗ ${name} ${extra}`);
  }
}

const apiKey = 'fake-key';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function signUp(email, password = 'rahasia123') {
  const r = await fetch(`${AUTH}/accounts:signUp?key=${apiKey}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const j = await r.json();
  if (!j.idToken) throw new Error(`signUp ${email} gagal: ${JSON.stringify(j)}`);
  return { uid: j.localId, token: j.idToken, email };
}

async function call(name, token, data) {
  const r = await fetch(`${FN}/${name}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify({ data }),
  });
  const j = await r.json().catch(() => ({}));
  return {
    http: r.status,
    ok: r.status === 200 && !j.error,
    result: j.result,
    error: j.error,
    message: j.error?.message ?? '',
  };
}

async function fsSet(path, data) {
  const r = await fetch(`${DB}/${path}`, {
    method: 'PATCH',
    headers: { ...OWNER, 'Content-Type': 'application/json' },
    body: JSON.stringify({ fields: toFields(data) }),
  });
  if (!r.ok) throw new Error(`seed ${path} gagal: ${r.status} ${await r.text()}`);
}

function toFields(obj) {
  const out = {};
  for (const [k, v] of Object.entries(obj)) {
    if (v === null) out[k] = { nullValue: null };
    else if (typeof v === 'string') out[k] = { stringValue: v };
    else if (typeof v === 'boolean') out[k] = { booleanValue: v };
    else if (typeof v === 'number') {
      // integerValue wajib string angka bulat; 4.9 harus doubleValue.
      out[k] = Number.isInteger(v)
        ? { integerValue: String(v) }
        : { doubleValue: v };
    }
    else if (typeof v === 'object') out[k] = { mapValue: { fields: toFields(v) } };
  }
  return out;
}

function fromFields(fields = {}) {
  const out = {};
  for (const [k, v] of Object.entries(fields)) {
    if ('stringValue' in v) out[k] = v.stringValue;
    else if ('integerValue' in v) out[k] = Number(v.integerValue);
    else if ('doubleValue' in v) out[k] = Number(v.doubleValue);
    else if ('booleanValue' in v) out[k] = v.booleanValue;
    else if ('nullValue' in v) out[k] = null;
    else if ('timestampValue' in v) out[k] = v.timestampValue;
    else if ('arrayValue' in v) out[k] = (v.arrayValue.values ?? []).map((x) => fromFields({ x }).x);
    else if ('mapValue' in v) out[k] = fromFields(v.mapValue.fields ?? {});
  }
  return out;
}

async function fsGet(path, token) {
  const r = await fetch(`${DB}/${path}`, {
    headers: token ? { Authorization: `Bearer ${token}` } : OWNER,
  });
  if (!r.ok) return null;
  return fromFields((await r.json()).fields ?? {});
}

async function queryLedger(uid) {
  const r = await fetch(`${DB}:runQuery`, {
    method: 'POST',
    headers: { ...OWNER, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: 'ledger' }],
        where: {
          fieldFilter: {
            field: { fieldPath: 'userId' },
            op: 'EQUAL',
            value: { stringValue: uid },
          },
        },
      },
    }),
  });
  return (await r.json())
    .filter((x) => x.document)
    .map((x) => fromFields(x.document.fields));
}

// ---------------------------------------------------------------------------
// Persiapan: katalog & konfigurasi deterministik (lewat owner, bypass rules)
// ---------------------------------------------------------------------------
async function seed() {
  await fsSet('products/1', {
    name: 'Cloud Marshmallow Slide', emoji: '🩴', price: 100000, rating: 4.9,
    stock: 10, active: true, isActive: true, desc: 'uji', category: 'Wanita',
  });
  await fsSet('products/2', {
    name: 'Pastel Blossom Clogs', emoji: '👡', price: 50000, rating: 4.9,
    stock: 2, active: true, isActive: true, desc: 'uji stok',
    category: 'Wanita',
  });
  await fsSet('config/store', {
    storeName: 'Swanvacation', adminBank: 'BCA 123 a.n. Uji',
    freeShippingMin: 500000, flatShipping: 10000, pointsPerRupiah: 10000,
  });
  await fsSet('vouchers/DISKONSUMMER', {
    code: 'DISKONSUMMER', type: 'fixed', value: 15000, minSpend: 0, isActive: true,
  });
}

// ---------------------------------------------------------------------------
const run = async () => {
  console.log('\n== Fase 2: Functions (transaksi server-authoritative) ==\n');
  await seed();

  const stamp = Date.now();
  const buyer = await signUp(`fase2-buyer-${stamp}@contoh.test`);
  const admin = await signUp(`fase2-admin-${stamp}@contoh.test`);

  // Profil buyer (role customer, poin 0) + admin (role admin, server-only field).
  // Tunggu sebentar: trigger onUserCreated juga menulis dokumen ini, dan bisa
  // menimpa role kalau balapan.
  await sleep(2500);
  await fsSet(`users/${buyer.uid}`, { uid: buyer.uid, email: buyer.email, role: 'customer', points: 0, earned: 0 });
  await fsSet(`users/${admin.uid}`, { uid: admin.uid, email: admin.email, role: 'admin', points: 0, earned: 0 });
  await sleep(500);

  console.log('1. placeOrder — harga & total dihitung server');
  const orderId = `SL-TEST${stamp.toString(36).toUpperCase()}`;
  const placed = await call('placeOrder', buyer.token, {
    orderId,
    items: [{ productId: '1', qty: 2 }],
    method: 'GoPay',
    address: 'Jl. Uji No. 1',
  });
  ok('placeOrder sukses', placed.ok, placed.message);
  ok('subtotal dari server = 200000', placed.result?.subtotal === 200000, `dapat ${placed.result?.subtotal}`);
  ok('ongkir 10000 (belum gratis)', placed.result?.shipping === 10000);
  ok('total = 210000', placed.result?.total === 210000, `dapat ${placed.result?.total}`);
  ok('proyeksi poin = 21', placed.result?.earnedPoints === 21);

  const p1 = await fsGet('products/1');
  ok('stok produk 1 turun 10 -> 8', p1?.stock === 8, `dapat ${p1?.stock}`);

  const order = await fsGet(`orders/${orderId}`);
  ok('dokumen order dibuat server', order?.userId === buyer.uid && order?.total === 210000);
  ok('order punya statusHistory', (order?.statusHistory ?? []).length >= 1);

  const ledger1 = await queryLedger(buyer.uid);
  ok('escrow_hold tercatat 210000',
    ledger1.some((l) => l.type === 'escrow_hold' && l.amount === 210000 && l.status === 'held'),
    JSON.stringify(ledger1));

  console.log('\n2. placeOrder — serangan & validasi');
  const hackTotal = await call('placeOrder', buyer.token, {
    orderId: `SL-HACK${stamp.toString(36).toUpperCase()}`,
    items: [{ productId: '1', qty: 1 }],
    method: 'GoPay',
    total: 1, // klien mencoba memaksa total — harus diabaikan
  });
  ok('total karangan klien diabaikan', hackTotal.result?.total === 110000, `dapat ${hackTotal.result?.total}`);

  const overStock = await call('placeOrder', buyer.token, {
    orderId: `SL-STOK${stamp.toString(36).toUpperCase()}`,
    items: [{ productId: '2', qty: 3 }],
    method: 'GoPay',
  });
  ok('qty melebihi stok ditolak', !overStock.ok && overStock.message.includes('Stok'), overStock.message);

  const badQty = await call('placeOrder', buyer.token, {
    orderId: `SL-QTY${stamp.toString(36).toUpperCase()}`,
    items: [{ productId: '1', qty: 0 }],
    method: 'GoPay',
  });
  ok('qty 0 ditolak', !badQty.ok, badQty.message);

  const anon = await call('placeOrder', null, {
    orderId: `SL-ANON${stamp.toString(36).toUpperCase()}`,
    items: [{ productId: '1', qty: 1 }],
    method: 'GoPay',
  });
  ok('tanpa login ditolak', !anon.ok, anon.message);

  console.log('\n3. claimVoucher — tukar poin harus atomik');
  const poor = await call('claimVoucher', buyer.token, { pointsCost: 1000, value: 15000 });
  ok('poin kurang -> ditolak', !poor.ok && poor.message.includes('Poin belum cukup'), poor.message);

  await fsSet(`users/${buyer.uid}`, { uid: buyer.uid, email: buyer.email, role: 'customer', points: 5000, earned: 0 });
  const claim = await call('claimVoucher', buyer.token, { pointsCost: 1000, value: 15000 });
  ok('tukar 1000 poin -> 1 voucher', claim.ok && claim.result?.pointsLeft === 4000, JSON.stringify(claim.result));
  const code = claim.result?.code;
  ok('kode voucher berpola POIN######', /^POIN\d{6}$/.test(code ?? ''), code);

  const claimDoc = await fsGet(`users/${buyer.uid}/vouchers/${code}`);
  ok('voucher tersimpan status aktif', claimDoc?.status === 'aktif' && claimDoc?.value === 15000);

  const uAfter = await fsGet(`users/${buyer.uid}`);
  ok('poin di dokumen user = 4000', uAfter?.points === 4000, `dapat ${uAfter?.points}`);

  const ledgerRedeem = await queryLedger(buyer.uid);
  ok('points_redeem -1000 tercatat',
    ledgerRedeem.some((l) => l.type === 'points_redeem' && l.amount === -1000));

  console.log('\n4. placeOrder + voucher (klaim pribadi & kode katalog)');
  const withOwn = await call('placeOrder', buyer.token, {
    orderId: `SL-OWN${stamp.toString(36).toUpperCase()}`,
    items: [{ productId: '1', qty: 1 }],
    method: 'GoPay',
    voucherCode: code,
  });
  ok('voucher poin memotong 15000', withOwn.result?.discount === 15000, `dapat ${withOwn.result?.discount}`);
  ok('total = 100000 - 15000 + 10000 = 95000', withOwn.result?.total === 95000, `dapat ${withOwn.result?.total}`);

  const reuse = await call('placeOrder', buyer.token, {
    orderId: `SL-REUSE${stamp.toString(36).toUpperCase()}`,
    items: [{ productId: '1', qty: 1 }],
    method: 'GoPay',
    voucherCode: code,
  });
  ok('voucher sama tidak bisa dipakai 2x', !reuse.ok && reuse.message.includes('sudah dipakai'), reuse.message);

  const voucherOrderId = `SL-KAT${stamp.toString(36).toUpperCase()}`;
  const withCatalog = await call('placeOrder', buyer.token, {
    orderId: voucherOrderId,
    items: [{ productId: '1', qty: 1 }],
    method: 'OVO',
    voucherCode: 'DISKONSUMMER',
  });
  ok('kode promo katalog dipakai', withCatalog.result?.discount === 15000, JSON.stringify(withCatalog.result));
  const catalogClaim = await fsGet(`users/${buyer.uid}/vouchers/DISKONSUMMER`);
  ok('kode katalog ditandai terpakai', catalogClaim?.status === 'terpakai');

  const unknown = await call('placeOrder', buyer.token, {
    orderId: `SL-XX${stamp.toString(36).toUpperCase()}`,
    items: [{ productId: '1', qty: 1 }],
    method: 'GoPay',
    voucherCode: 'NGASAL123',
  });
  ok('voucher tidak dikenal ditolak', !unknown.ok, unknown.message);

  console.log('\n5. setOrderStatus — otorisasi & transisi');
  // Pastikan role admin masih utuh (trigger auth bisa menimpanya).
  await fsSet(`users/${admin.uid}`, { uid: admin.uid, email: admin.email, role: 'admin', points: 0, earned: 0 });
  const custShip = await call('setOrderStatus', buyer.token, { orderId, status: 'Dikirim' });
  ok('pelanggan tidak bisa set Dikirim', !custShip.ok, custShip.message);

  const otherUser = await signUp(`fase2-other-${stamp}@contoh.test`);
  await fsSet(`users/${otherUser.uid}`, { uid: otherUser.uid, role: 'customer', points: 0 });
  const stranger = await call('setOrderStatus', otherUser.token, { orderId, status: 'Dibatalkan' });
  ok('user lain tidak bisa ubah pesanan orang', !stranger.ok, stranger.message);

  const proof = await call('setOrderStatus', buyer.token, { orderId, status: 'Menunggu Verifikasi' });
  ok('pembeli kirim bukti -> Menunggu Verifikasi', proof.ok && proof.result?.status === 'Menunggu Verifikasi', proof.message);

  const ship = await call('setOrderStatus', admin.token, { orderId, status: 'Dikirim', resi: 'JP123456', courier: 'JNE' });
  ok('admin bisa kirim (Dikirim + resi)', ship.ok, ship.message);
  const shipped = await fsGet(`orders/${orderId}`);
  ok('resi tersimpan di order', shipped?.resi === 'JP123456');

  const receive = await call('setOrderStatus', buyer.token, { orderId, status: 'Diterima' });
  ok('pembeli konfirmasi Diterima', receive.ok, receive.message);

  console.log('\n6. Selesai -> escrow dilepas + poin masuk');
  const done = await call('setOrderStatus', admin.token, { orderId, status: 'Selesai' });
  ok('admin set Selesai', done.ok, done.message);
  ok('efek samping tercatat', JSON.stringify(done.result?.sideEffects) === '["escrow_release","points_earn"]', JSON.stringify(done.result));
  ok('poin didapat = 21', done.result?.earnedPoints === 21);

  const ledgerDone = await queryLedger(buyer.uid);
  ok('escrow_release 210000 tercatat',
    ledgerDone.some((l) => l.type === 'escrow_release' && l.amount === 210000 && l.status === 'released'));
  ok('points_earn 21 tercatat',
    ledgerDone.some((l) => l.type === 'points_earn' && l.amount === 21));

  const uDone = await fsGet(`users/${buyer.uid}`);
  ok('poin user naik 4000 -> 4021', uDone?.points === 4021, `dapat ${uDone?.points}`);
  ok('earned = 21 (bukan total belanja)', uDone?.earned === 21, `dapat ${uDone?.earned}`);

  const again = await call('setOrderStatus', admin.token, { orderId, status: 'Selesai' });
  ok('set Selesai 2x tidak menggandakan escrow', again.ok && again.result?.noop === true, JSON.stringify(again.result));
  const ledgerTwice = await queryLedger(buyer.uid);
  ok('escrow_release tetap 1 baris',
    ledgerTwice.filter((l) => l.type === 'escrow_release').length === 1);

  console.log('\n7. Refund -> dana kembali + stok pulih');
  const refundOrderId = `SL-REF${stamp.toString(36).toUpperCase()}`;
  await call('placeOrder', buyer.token, {
    orderId: refundOrderId, items: [{ productId: '2', qty: 2 }], method: 'DANA',
  });
  const stockAfterOrder = (await fsGet('products/2'))?.stock;
  const refund = await call('setOrderStatus', admin.token, {
    orderId: refundOrderId, status: 'Refund', note: 'Barang rusak',
  });
  ok('admin refund', refund.ok, refund.message);
  ok('stok dikembalikan 0 -> 2', (await fsGet('products/2'))?.stock === (stockAfterOrder ?? 0) + 2,
    `sebelum ${stockAfterOrder}, sesudah ${(await fsGet('products/2'))?.stock}`);
  const ledgerRefund = await queryLedger(buyer.uid);
  ok('escrow_refund tercatat',
    ledgerRefund.some((l) => l.type === 'escrow_refund' && l.orderId === refundOrderId));

  console.log('\n8. getWallet — ringkasan dari server');
  const wallet = await call('getWallet', buyer.token, {});
  ok('getWallet sukses', wallet.ok, wallet.message);
  // escrow masih ditahan = HACK 110000 + OWN 95000 + KAT 95000
  ok('escrow = 300000 (3 pesanan belum selesai)', wallet.result?.escrow === 300000, JSON.stringify(wallet.result));
  ok('refunded = 110000', wallet.result?.refunded === 110000, JSON.stringify(wallet.result));
  ok('paidSeller = 210000', wallet.result?.paidSeller === 210000, JSON.stringify(wallet.result));
  ok('points = 4021', wallet.result?.points === 4021, JSON.stringify(wallet.result));

  console.log('\n9. notifikasi dibuat server');
  const notifSnap = await fetch(
    `${DB}/notifications?pageSize=50`,
    { headers: OWNER },
  );
  const notifs = ((await notifSnap.json()).documents ?? []).map((d) => fromFields(d.fields));
  const mine = notifs.filter((n) => n.userId === buyer.uid);
  ok(`notifikasi untuk buyer >= 5 (dapat ${mine.length})`, mine.length >= 5);
  ok('ada notifikasi "Pesanan dibuat"', mine.some((n) => (n.title ?? '').includes('Pesanan dibuat')));
  ok('ada notifikasi perubahan status', mine.some((n) => (n.title ?? '').includes('Dikirim')));

  console.log(`\n=== ${pass} cek lolos, ${failures.length} gagal ===`);

  // PATCH Firestore MENGGANTI seluruh dokumen, jadi seed() di atas menulis
  // ulang produk 1 & 2 (harga uji 100000/50000, stok 10/2). Kembalikan ke
  // nilai katalog asli supaya app yang memakai emulator yang sama tidak
  // menampilkan harga/stok bekas tes.
  await fsSet('products/1', {
    name: 'Cloud Marshmallow Slide', emoji: '🩴', price: 350000, rating: 4.9,
    stock: 50, active: true, isActive: true, desc: 'Bantalan ekstra empuk',
    category: 'Wanita',
  });
  await fsSet('products/2', {
    name: 'Pastel Blossom Clogs', emoji: '👡', price: 280000, rating: 4.9,
    stock: 40, active: true, isActive: true, desc: 'Termasuk 3 free charms',
    category: 'Wanita',
  });
  console.log('katalog produk 1 & 2 dikembalikan ke nilai seed');

  if (failures.length) {
    console.log(failures.map((f) => `  - ${f}`).join('\n'));
    process.exit(1);
  }
};

run().catch((e) => {
  console.error('\nSkrip gagal:', e.message);
  process.exit(1);
});
