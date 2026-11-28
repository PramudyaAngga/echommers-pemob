/**
 * Bikin 2 akun demo di EMULATOR + 1 pesanan contoh, biar ganti-ganti akun
 * (admin ⇄ pelanggan) cukup satu klik dari layar login — nggak perlu ngetik
 * email/sandi, nggak perlu promosi manual.
 *
 *   admin@demo.test       role admin     → panel Admin (verifikasi pembayaran)
 *   pelanggan@demo.test   role customer  → toko, punya 1 pesanan "Menunggu
 *                                          Verifikasi" siap diverifikasi admin
 *
 * Sandi keduanya: rahasia123
 *
 * Dipanggil otomatis oleh dev.ps1 (aman diulang kapan saja).
 * Pakai manual: node tool/seed_demo_accounts.mjs
 *
 * Catatan: peran `role` itu field server-only — rules melarang klien
 * menulisnya, jadi skrip ini memakai REST emulator dengan `Bearer owner`.
 */
import zlib from 'node:zlib';

const PROJECT = 'pemob-61501';
const DB = `http://127.0.0.1:8090/v1/projects/${PROJECT}/databases/(default)/documents`;
const AUTH = `http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1`;
const OWNER = { Authorization: 'Bearer owner' };

const PASSWORD = 'rahasia123';
const DEMO = [
  { email: 'admin@demo.test', name: 'Admin Demo', role: 'admin' },
  { email: 'pelanggan@demo.test', name: 'Pelanggan Demo', role: 'customer' },
];
const DEMO_ORDER = 'SL-DEMO1';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function jpost(url, body, headers = {}) {
  const r = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...headers },
    body: JSON.stringify(body),
  });
  return { http: r.status, body: await r.json().catch(() => ({})) };
}

async function jpatch(url, body) {
  const r = await fetch(url, {
    method: 'PATCH',
    headers: { 'Content-Type': 'application/json', ...OWNER },
    body: JSON.stringify(body),
  });
  return { http: r.status, body: await r.json().catch(() => ({})) };
}

async function jget(url) {
  const r = await fetch(url, { headers: OWNER });
  return { http: r.status, body: await r.json().catch(() => ({})) };
}

/** Bikin akun kalau belum ada; kalau sudah, langsung masuk. Balikin uid. */
async function ensureAccount(email, name) {
  const up = await jpost(`${AUTH}/accounts:signUp?key=fake-key`, {
    email,
    password: PASSWORD,
    displayName: name,
    returnSecureToken: true,
  });
  if (up.body.localId) return { uid: up.body.localId, created: true };

  const in_ = await jpost(`${AUTH}/accounts:signInWithPassword?key=fake-key`, {
    email,
    password: PASSWORD,
    returnSecureToken: true,
  });
  if (in_.body.localId) return { uid: in_.body.localId, created: false };
  throw new Error(
    `${email}: gagal bikin/masuk akun demo — ${JSON.stringify(in_.body.error ?? in_.body)}`,
  );
}

/**
 * Tunggu dokumen profil dibuat trigger `onUserCreated`.
 *
 * Penting: trigger menulis `role: customer` belakangan. Kalau kita menulis
 * role admin sebelum itu mendarat, tulisan trigger menimpanya dan akun admin
 * diam-diam jadi pelanggan.
 */
async function waitProfile(uid, tries = 40, delayMs = 700) {
  for (let i = 0; i < tries; i++) {
    const { body } = await jget(`${DB}/users/${uid}`);
    if (body.fields) return true;
    await sleep(delayMs);
  }
  return false;
}

async function upsertProfile(uid, email, name, role) {
  const ok = await waitProfile(uid);
  if (!ok) {
    console.log(`   ! profil users/${uid} belum muncul — tetep nulis role ${role}`);
  }
  const { http } = await jpatch(
    `${DB}/users/${uid}?updateMask.fieldPaths=role&updateMask.fieldPaths=name&updateMask.fieldPaths=email&updateMask.fieldPaths=username`,
    {
      fields: {
        role: { stringValue: role },
        name: { stringValue: name },
        email: { stringValue: email },
        username: { stringValue: name },
      },
    },
  );
  return http;
}

/** Bukti bayar palsu yang kelihatan (kotak magenta) — PNG 64x40. */
function magentaPng() {
  const w = 64,
    h = 40;
  const raw = Buffer.concat(
    Array.from({ length: h }, () =>
      Buffer.concat([Buffer.from([0]), Buffer.from(Array.from({ length: w * 3 }, (_, i) => [220, 20, 90][i % 3]))]),
    ),
  );
  const chunk = (type, data) => {
    const len = Buffer.alloc(4);
    len.writeUInt32BE(data.length);
    const body = Buffer.concat([Buffer.from(type), data]);
    const crc = Buffer.alloc(4);
    crc.writeUInt32BE(zlib.crc32(body) >>> 0);
    return Buffer.concat([len, body, crc]);
  };
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0);
  ihdr.writeUInt32BE(h, 4);
  ihdr[8] = 8;
  ihdr[9] = 2;
  const png = Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw)),
    chunk('IEND', Buffer.alloc(0)),
  ]);
  return `data:image/png;base64,${png.toString('base64')}`;
}

/** Satu pesanan menunggu verifikasi buat pemilik uid pelanggan demo. */
async function ensureDemoOrder(uid) {
  const nowIso = new Date().toISOString();
  const existing = await jget(`${DB}/orders/${DEMO_ORDER}`);
  const status = existing.body?.fields?.status?.stringValue;
  if (status && status !== 'Menunggu Verifikasi') {
    return `dilewati (sudah lanjut: ${status})`;
  }
  const fields = {
    id: { stringValue: DEMO_ORDER },
    userId: { stringValue: uid },
    method: { stringValue: 'Transfer ke Admin' },
    items: {
      arrayValue: {
        values: [
          {
            mapValue: {
              fields: {
                productId: { stringValue: '2' },
                name: { stringValue: 'Pastel Blossom Clogs' },
                emoji: { stringValue: '🩴' },
                price: { integerValue: '280000' },
                qty: { integerValue: '1' },
              },
            },
          },
        ],
      },
    },
    subtotal: { integerValue: '280000' },
    discount: { integerValue: '0' },
    shipping: { integerValue: '10000' },
    total: { integerValue: '290000' },
    voucherCode: { nullValue: null },
    address: { stringValue: 'Jl. Demo Raya No. 1, Jakarta' },
    rating: { integerValue: '0' },
    escrowReleased: { booleanValue: false },
    escrowRefunded: { booleanValue: false },
    pointsAwarded: { booleanValue: false },
    createdAt: { stringValue: nowIso },
    createdAtTs: { timestampValue: nowIso },
    updatedAt: { timestampValue: nowIso },
    payProof: { stringValue: magentaPng() },
    courier: { stringValue: '' },
    resi: { stringValue: '' },
    status: { stringValue: 'Menunggu Verifikasi' },
    statusHistory: {
      arrayValue: {
        values: [
          {
            mapValue: {
              fields: {
                status: { stringValue: 'Menunggu Pembayaran' },
                by: { stringValue: 'system' },
                at: { timestampValue: nowIso },
              },
            },
          },
          {
            mapValue: {
              fields: {
                status: { stringValue: 'Menunggu Verifikasi' },
                by: { stringValue: 'customer' },
                at: { timestampValue: nowIso },
              },
            },
          },
        ],
      },
    },
  };
  const { http } = await jpatch(`${DB}/orders/${DEMO_ORDER}`, { fields });
  return http === 200 ? 'siap' : `gagal (HTTP ${http})`;
}

async function main() {
  console.log('\nAkun demo (sandi: rahasia123):');
  let customerUid = null;
  for (const d of DEMO) {
    const { uid, created } = await ensureAccount(d.email, d.name);
    const http = await upsertProfile(uid, d.email, d.name, d.role);
    if (d.role === 'customer') customerUid = uid;
    console.log(
      `  ${created ? '+' : '='} ${d.email.padEnd(24)} role ${d.role.padEnd(8)} ${uid} (profil HTTP ${http})`,
    );
  }
  if (customerUid) {
    console.log(`\nPesanan contoh untuk pelanggan demo: ${await ensureDemoOrder(customerUid)}`);
  }
  console.log(
    '\nDi app: layar login → tombol "Masuk sebagai Admin demo" / "Masuk sebagai Pelanggan demo".\n' +
      'Ganti-ganti akun: dari dalam app ada tombol "Ganti akun demo" juga.\n',
  );
}

main().catch((e) => {
  console.error(`\n[x] ${e.message}`);
  console.error('    Emulator hidup? Jalankan dev.ps1 (atau firebase emulators:start).\n');
  process.exit(1);
});
