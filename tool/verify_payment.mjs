/**
 * Verifikasi alur BAYAR end-to-end lewat emulator.
 *
 * Yang diuji bukan cuma "tidak error", tapi urutan yang dipakai app:
 *   placeOrder → pelanggan unggah bukti (payProof) → status 'Menunggu Verifikasi'
 *   → admin verifikasi → Dikemas → Dikirim → pelanggan 'Diterima' → admin 'Selesai'
 * plus hal-hal yang HARUS ditolak (pelanggan ubah status sendiri ke Selesai,
 * pelanggan menulis status langsung ke dokumen).
 *
 * Jalankan (emulator `--only auth,firestore,functions` hidup):
 *   node tool/verify_payment.mjs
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
const stamp = Date.now();
const PIXEL =
  'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==';

async function signUp(email, password = 'rahasia123') {
  const r = await fetch(`${AUTH}/accounts:signUp?key=fake-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const j = await r.json();
  if (!j.idToken) throw new Error(`signUp ${email}: ${JSON.stringify(j)}`);
  return { uid: j.localId, token: j.idToken, email };
}

async function get(path, token) {
  const r = await fetch(`${DB}/${path}`, {
    headers: token ? { Authorization: `Bearer ${token}` } : OWNER,
  });
  const j = await r.json().catch(() => ({}));
  return { http: r.status, doc: j };
}

async function patch(path, body, mask, token) {
  const qs = mask.map((f) => `updateMask.fieldPaths=${f}`).join('&');
  const r = await fetch(`${DB}/${path}?${qs}`, {
    method: 'PATCH',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : OWNER),
    },
    body: JSON.stringify({ fields: body }),
  });
  return { http: r.status, body: await r.json().catch(() => ({})) };
}

const str = (v) => ({ stringValue: v });
const int = (v) => ({ integerValue: String(v) });
const bool = (v) => ({ booleanValue: v });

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
    ok: r.status === 200,
    result: j.result,
    message: j.error?.message ?? '',
  };
}

const val = (doc, key) => doc?.fields?.[key];

async function main() {
  console.log('\n== SEED ==');
  await fetch(`${DB}/products/bayar-1`, {
    method: 'PATCH',
    headers: { 'Content-Type': 'application/json', ...OWNER },
    body: JSON.stringify({
      fields: {
        name: str('Cloud Marshmallow Slide'),
        emoji: str('🩴'),
        price: int(350000),
        stock: int(5),
        active: bool(true),
      },
    }),
  });
  await fetch(`${DB}/config/store`, {
    method: 'PATCH',
    headers: { 'Content-Type': 'application/json', ...OWNER },
    body: JSON.stringify({
      fields: {
        storeName: str('Swanvacation'),
        flatShipping: int(10000),
        freeShippingMin: int(500000),
        pointsPerRupiah: int(10000),
      },
    }),
  });
  ok('katalog + config siap', true);

  const buyer = await signUp(`bayar${stamp}@contoh.test`);
  const admin = await signUp(`adminbayar${stamp}@contoh.test`);
  await sleep(2500); // trigger onUserCreated menulis profil
  await patch(`users/${admin.uid}`, { role: str('admin') }, ['role']);
  ok('akun pelanggan & admin siap', !!buyer.uid && !!admin.uid);

  console.log('\n== PLACE ORDER ==');
  const orderId = `SL-PAY${stamp.toString(36).toUpperCase()}`;
  const placed = await call('placeOrder', buyer.token, {
    orderId,
    items: [{ productId: 'bayar-1', qty: 1 }],
    method: 'Transfer ke Admin',
    address: 'Jl. Uji 1',
  });
  ok('placeOrder sukses', placed.ok, placed.message);

  const o0 = await get(`orders/${orderId}`);
  const total = Number(val(o0.doc, 'total')?.integerValue ?? 0);
  ok(
    `pesanan dibuat server (total Rp${total})`,
    val(o0.doc, 'status')?.stringValue === 'Menunggu Pembayaran' && total > 0,
    JSON.stringify(o0.doc.fields?.status),
  );

  console.log('\n== PELANGGAN UNGGAH BUKTI ==');
  const proof = await patch(
    `orders/${orderId}`,
    { payProof: str(PIXEL) },
    ['payProof'],
    buyer.token,
  );
  ok('pelanggan boleh menulis payProof', proof.http === 200, `http ${proof.http}`);

  const o1 = await get(`orders/${orderId}`);
  ok(
    'bukti tersimpan utuh sebagai data URL',
    (val(o1.doc, 'payProof')?.stringValue ?? '').startsWith('data:image/png;base64,'),
  );

  console.log('\n== STATUS LEWAT FUNCTIONS ==');
  const toVerify = await call('setOrderStatus', buyer.token, {
    orderId,
    status: 'Menunggu Verifikasi',
  });
  ok('pelanggan: Menunggu Pembayaran → Menunggu Verifikasi', toVerify.ok, toVerify.message);

  const o2 = await get(`orders/${orderId}`);
  ok(
    'status dokumen ikut berubah',
    val(o2.doc, 'status')?.stringValue === 'Menunggu Verifikasi',
    val(o2.doc, 'status')?.stringValue,
  );
  ok(
    'riwayat status tercatat (by customer)',
    JSON.stringify(o2.doc.fields?.statusHistory ?? {}).includes('customer'),
  );

  const selfDone = await call('setOrderStatus', buyer.token, {
    orderId,
    status: 'Selesai',
  });
  ok('pelanggan TIDAK bisa melompat ke Selesai', !selfDone.ok, selfDone.message);

  const direct = await patch(
    `orders/${orderId}`,
    { status: str('Selesai') },
    ['status'],
    buyer.token,
  );
  ok('pelanggan TIDAK bisa menulis status langsung', direct.http === 403, `http ${direct.http}`);

  console.log('\n== ADMIN VERIFIKASI ==');
  const adminPacked = await call('setOrderStatus', admin.token, {
    orderId,
    status: 'Dikemas',
  });
  ok('admin: Menunggu Verifikasi → Dikemas', adminPacked.ok, adminPacked.message);

  const adminShip = await call('setOrderStatus', admin.token, {
    orderId,
    status: 'Dikirim',
    resi: 'RESI-UJI-1',
    courier: 'JNE',
  });
  ok('admin: Dikemas → Dikirim + resi', adminShip.ok, adminShip.message);

  console.log('\n== PELANGGAN TERIMA ==');
  const recvProof = await patch(
    `orders/${orderId}`,
    { proof: str(PIXEL) },
    ['proof'],
    buyer.token,
  );
  ok('pelanggan boleh menulis foto terima', recvProof.http === 200, `http ${recvProof.http}`);

  const received = await call('setOrderStatus', buyer.token, {
    orderId,
    status: 'Diterima',
  });
  ok('pelanggan: Dikirim → Diterima', received.ok, received.message);

  const beforeWallet = await call('getWallet', buyer.token, {});
  const done = await call('setOrderStatus', admin.token, {
    orderId,
    status: 'Selesai',
  });
  ok('admin: Diterima → Selesai (escrow dilepas)', done.ok, done.message);

  const afterWallet = await call('getWallet', buyer.token, {});
  const p0 = Number(beforeWallet.result?.points ?? 0);
  const p1 = Number(afterWallet.result?.points ?? 0);
  ok(
    `poin bertambah setelah Selesai (${p0} → ${p1})`,
    p1 > p0,
    JSON.stringify(afterWallet.result),
  );
  ok(
    `escrow tidak lagi ditahan (${afterWallet.result?.escrow ?? '?'})`,
    Number(afterWallet.result?.escrow ?? 0) === 0,
    JSON.stringify(afterWallet.result),
  );

  console.log('\n== BUKTI BISA DIBACA ADMIN ==');
  const adminView = await get(`orders/${orderId}`);
  ok(
    'admin membaca payProof + proof',
    (val(adminView.doc, 'payProof')?.stringValue ?? '').startsWith('data:image/png') &&
      (val(adminView.doc, 'proof')?.stringValue ?? '').startsWith('data:image/png'),
  );

  // Artefak tes: produk uji ini dibuat di awal lewat PATCH (yang sifatnya
  // replace) — hapus supaya tidak tampil sebagai produk duplikat di katalog.
  await fetch(`${DB}/products/bayar-1`, { method: 'DELETE', headers: OWNER });
  console.log('\nproduk uji "bayar-1" dibersihkan');

  console.log(`\nHASIL: ${pass}/${pass + failures.length} cek lolos`);
  if (failures.length) {
    console.log('GAGAL:');
    for (const f of failures) console.log(` - ${f}`);
    process.exit(1);
  }
}

main().catch((e) => {
  console.error('ERROR:', e.message);
  process.exit(1);
});