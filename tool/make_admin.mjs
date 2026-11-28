/**
 * Jadikan sebuah akun jadi admin di EMULATOR (untuk menguji panel admin:
 * verifikasi bukti bayar, ubah status pesanan, dsb).
 *
 * Peran admin dibaca dari dokumen `users/{uid}.role` — field itu server-only
 * (client dilarang menulisnya lewat rules), jadi skrip ini memakai REST
 * emulator dengan `Authorization: Bearer owner`.
 *
 * Pakai:
 *   node tool/make_admin.mjs nama@email.com          # jadikan admin
 *   node tool/make_admin.mjs nama@email.com --cabut  # balik jadi pelanggan
 *   node tool/make_admin.mjs --daftar                # lihat semua akun
 *
 * Setelah jalan: reload app (F5) atau keluar-masuk lagi. Peran dibaca ulang
 * saat app start / sesudah login.
 */
const PROJECT = 'pemob-61501';
const DB = `http://127.0.0.1:8090/v1/projects/${PROJECT}/databases/(default)/documents`;
const AUTH_ADMIN = `http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/projects/${PROJECT}`;

const OWNER = { Authorization: 'Bearer owner' };

const args = process.argv.slice(2);
const cabut = args.includes('--cabut');
const daftar = args.includes('--daftar');
const email = args.find((a) => !a.startsWith('--'));

async function listAccounts() {
  // Emulator mengekspos daftar akun di `accounts:query` (butuh Bearer owner).
  const r = await fetch(`${AUTH_ADMIN}/accounts:query`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...OWNER },
    body: JSON.stringify({}),
  });
  const j = await r.json().catch(() => ({}));
  return (j.userInfo ?? j.users ?? []).map((u) => ({
    uid: u.localId,
    email: u.email ?? '(tanpa email)',
  }));
}

async function findUid(mail) {
  const r = await fetch(`${AUTH_ADMIN}/accounts:lookup`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...OWNER },
    body: JSON.stringify({ email: [mail] }),
  });
  const j = await r.json().catch(() => ({}));
  const u = (j.users ?? [])[0];
  return u?.localId ?? null;
}

async function setRole(uid, role) {
  const r = await fetch(
    `${DB}/users/${uid}?updateMask.fieldPaths=role`,
    {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json', ...OWNER },
      body: JSON.stringify({ fields: { role: { stringValue: role } } }),
    },
  );
  return { http: r.status, body: await r.json().catch(() => ({})) };
}

async function main() {
  if (daftar || !email) {
    const all = await listAccounts();
    console.log(`\nAkun di emulator (${all.length}):`);
    for (const a of all) console.log(` - ${a.email}  ${a.uid}`);
    console.log('\nJadikan admin:  node tool/make_admin.mjs nama@email.com');
    return;
  }

  const uid = await findUid(email);
  if (!uid) {
    console.log(`\n✗ Akun ${email} belum ada di emulator.`);
    console.log('  Daftar/masuk dulu lewat app (akun emulator hilang kalau emulator restart),');
    console.log('  lalu jalankan skrip ini lagi.');
    console.log(`\n  Akun yang ada sekarang:`);
    for (const a of await listAccounts()) console.log(`   - ${a.email}`);
    process.exit(1);
  }

  const role = cabut ? 'customer' : 'admin';
  const res = await setRole(uid, role);
  if (res.http !== 200) {
    console.log(`✗ Gagal set role (http ${res.http}):`, JSON.stringify(res.body));
    process.exit(1);
  }

  const doc = await (
    await fetch(`${DB}/users/${uid}`, { headers: OWNER })
  ).json();
  const now = doc.fields?.role?.stringValue;

  console.log(`\n✓ ${email} → role "${now}" (uid ${uid})`);
  if (cabut) {
    console.log('  Reload app / keluar-masuk lagi: sekarang masuk sebagai pelanggan.');
  } else {
    console.log('\n  Langkah di app:');
    console.log('   1. reload halaman (F5) kalau masih login — sesi tersimpan,');
    console.log('      atau keluar lalu masuk lagi.');
    console.log('   2. app bakal buka area Admin (tab Verifikasi Pembayaran).');
  }
}

main().catch((e) => {
  console.error('ERROR:', e.message);
  process.exit(1);
});