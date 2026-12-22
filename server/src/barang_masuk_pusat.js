// Barang masuk yang dikirim dari Aplikasi Pusat ke satu toko.
// Server hanya mencatat perintahnya; PC toko yang menerapkan (stok masuk, HPP rata-rata dari stok toko itu sendiri,
// harga) lalu mengirim status balik: menunggu → diterapkan / gagal. Aturan isi sama dengan form Barang masuk di toko.
import { catatLog } from './akun.js';
import { pilih, satu } from './db.js';
import { periksaTingkatGrosir } from './harga.js';
import { simpanBaris } from './sinkron.js';
import { GalatPengguna, adalahUuid, bulat, buatId, isoUtc, teks, wajib } from './umum.js';

/** Nama supplier yang pernah tercatat (dikirim toko), tanpa duplikat. */
export async function daftarSupplier(kon) {
  return pilih(kon, "SELECT MIN(id) AS id, nama, MIN(jenis) AS jenis FROM supplier WHERE aktif = 1 GROUP BY nama ORDER BY (MIN(jenis) = 'toko_utama') DESC, nama");
}

export async function kirimBarangMasuk(kon, data, adminId) {
  wajib(adalahUuid(data.cabang_id), 'Pilih toko tujuan');
  wajib(await satu(kon, 'SELECT 1 AS ada FROM cabang WHERE id = ?', [data.cabang_id]), 'Toko tidak ditemukan', 404);
  const supplier = teks(data.supplier_nama, 'Supplier', { max: 120 });
  const faktur = teks(data.no_faktur, 'Nomor faktur / surat jalan', { max: 80 });
  wajib(Array.isArray(data.item) && data.item.length > 0, 'Belum ada barang');
  wajib(data.item.length <= 200, 'Maksimal 200 barang sekali kirim');
  const pakai = new Set();
  const item = [];
  for (const [i, x] of data.item.entries()) {
    const no = `Barang no. ${i + 1}`;
    wajib(adalahUuid(x?.barang_id), `${no}: barang tidak valid`);
    wajib(!pakai.has(x.barang_id), `${no}: barang ini sudah ada di daftar`);
    pakai.add(x.barang_id);
    wajib(await satu(kon, 'SELECT 1 AS ada FROM barang WHERE id = ?', [x.barang_id]), `${no}: barang tidak ditemukan`, 404);
    const jumlah = bulat(x.jumlah, `${no}: jumlah`, { min: 1 });
    const hpp = bulat(x.hpp, `${no}: HPP`, { min: 0 });
    const harga = bulat(x.harga_jual, `${no}: harga jual`, { min: 1 });
    wajib(hpp < harga, `${no}: harga jual harus lebih besar dari HPP`);
    const grosir = Array.isArray(x.grosir) ? x.grosir.map((g) => ({ min_qty: g?.min_qty, harga: g?.harga })) : [];
    wajib(grosir.length <= 10, `${no}: tingkat grosir maksimal 10`);
    const salah = Object.entries(periksaTingkatGrosir({ eceran: harga, hpp, tingkat: grosir }))[0];
    if (salah) throw new GalatPengguna(`${no}: grosir tingkat ${Number(salah[0]) + 1}: ${salah[1]}`);
    item.push({ barang_id: x.barang_id, jumlah, hpp, harga_jual: harga, grosir });
  }
  const id = buatId();
  await simpanBaris(kon, null, 'perintah_barang_masuk', {
    id,
    cabang_id: data.cabang_id,
    supplier_nama: supplier,
    no_faktur: faktur,
    item_json: JSON.stringify(item),
    dibuat_oleh: adminId,
    status: 'menunggu',
    pesan: null,
    barang_masuk_id: null,
    created_at: isoUtc(),
    diterapkan_pada: null,
  });
  await catatLog(kon, { penggunaId: adminId, aksi: 'kirim_barang_masuk_pusat', detail: { perintah_id: id, cabang_id: data.cabang_id, no_faktur: faktur, jumlah_jenis: item.length } });
  return { id };
}

export async function daftarBarangMasukPusat(kon, { status, cabang_id, batas = 100 } = {}) {
  const kondisi = [];
  const nilai = [];
  if (status) {
    wajib(['menunggu', 'diterapkan', 'gagal'].includes(status), 'status tidak dikenal');
    kondisi.push('p.status = ?');
    nilai.push(status);
  }
  if (cabang_id) {
    wajib(adalahUuid(cabang_id), 'cabang_id tidak valid');
    kondisi.push('p.cabang_id = ?');
    nilai.push(cabang_id);
  }
  const lim = Math.min(Math.max(Number(batas) || 100, 1), 300);
  const baris = await pilih(
    kon,
    'SELECT p.id, p.cabang_id, c.kode AS cabang_kode, c.nama AS cabang_nama, p.supplier_nama, p.no_faktur, p.item_json, p.status, p.pesan,' +
      ' p.created_at, p.diterapkan_pada, u.nama AS pembuat_nama FROM perintah_barang_masuk p JOIN cabang c ON c.id = p.cabang_id' +
      ' LEFT JOIN pengguna u ON u.id = p.dibuat_oleh' +
      (kondisi.length ? ` WHERE ${kondisi.join(' AND ')}` : '') +
      ' ORDER BY p.created_at DESC LIMIT ?',
    [...nilai, lim],
  );
  const ids = [...new Set(baris.flatMap((b) => JSON.parse(b.item_json).map((i) => i.barang_id)))];
  const nama = new Map();
  if (ids.length > 0) {
    for (const r of await pilih(kon, `SELECT id, nama, satuan FROM barang WHERE id IN (${ids.map(() => '?').join(',')})`, ids)) nama.set(r.id, r);
  }
  return baris.map(({ item_json, ...b }) => ({
    ...b,
    item: JSON.parse(item_json).map((i) => ({ ...i, nama: nama.get(i.barang_id)?.nama ?? '-', satuan: nama.get(i.barang_id)?.satuan ?? '' })),
  }));
}
