#!/usr/bin/env node
/**
 * Seed data awal ke Firestore Emulator (tanpa billing, tanpa service account).
 *
 * Pakai:
 *   node tool/seed_emulator.mjs
 *   node tool/seed_emulator.mjs --port=8090 --project=pemob-61501
 *
 * Sumber data: tool/seed.json (produk, config/store, voucher).
 * Auth: header `Bearer owner` = bypass rules di emulator.
 */
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const args = Object.fromEntries(
  process.argv.slice(2).map((a) => {
    const [k, v = 'true'] = a.replace(/^--/, '').split('=');
    return [k, v];
  }),
);

const PORT = Number(args.port ?? process.env.FIRESTORE_EMULATOR_PORT ?? 8090);
const PROJECT = args.project ?? process.env.GCLOUD_PROJECT ?? 'pemob-61501';
const BASE = `http://127.0.0.1:${PORT}/v1/projects/${PROJECT}/databases/(default)/documents`;

const seed = JSON.parse(readFileSync(join(here, 'seed.json'), 'utf8'));

/** Ubah nilai JS -> format Value Firestore REST. */
function val(v) {
  if (typeof v === 'string') return { stringValue: v };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') {
    return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  }
  if (Array.isArray(v)) return { arrayValue: { values: v.map(val) } };
  if (v && typeof v === 'object') {
    return {
      mapValue: {
        fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, val(x)])),
      },
    };
  }
  return { nullValue: null };
}

const toFields = (obj) =>
  Object.fromEntries(Object.entries(obj).map(([k, v]) => [k, val(v)]));

async function put(path, data) {
  const res = await fetch(`${BASE}/${path}`, {
    method: 'PATCH',
    headers: {
      Authorization: 'Bearer owner',
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ fields: toFields(data) }),
  });
  if (!res.ok) {
    throw new Error(`PATCH ${path} -> ${res.status} ${await res.text()}`);
  }
  return path;
}

const done = [];
for (const p of seed.products) {
  const { id, ...rest } = p;
  done.push(await put(`products/${id}`, rest));
}
done.push(await put('config/store', seed.config));
for (const v of seed.vouchers) {
  const { code, ...rest } = v;
  done.push(await put(`vouchers/${code}`, rest));
}

console.log(`✔ ${done.length} dokumen ditulis ke emulator ${PROJECT} (port ${PORT})`);
for (const d of done) console.log('  -', d);