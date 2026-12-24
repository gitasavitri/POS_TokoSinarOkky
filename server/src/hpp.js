// Ubah HPP tanpa barang masuk dari Aplikasi Pusat, dan usulan HPP dari kasir.
// Aturan sama dengan Aplikasi Toko (packages/pos_core/lib/src/ubah_hpp.dart): HPP tidak minus, harus beda dari HPP sekarang,
// riwayat hpp_barang hanya ditambah; usulan: yang memutuskan lebih dulu yang berlaku, keputusan kedua ditolak.
import { catatLog } from './akun.js';
import { pilih, satu } from './db.js';
import { simpanBaris } from './sinkron.js';
import { GalatPengguna, adalahUuid, bulat, buatId, isoUtc, wajib } from './umum.js';

const STATUS = ['menunggu', 'disetujui', 'ditolak'];

export async function hppSekarang(kon, cabangId, barangId) {
  const r = await satu(kon, 'SELECT hpp FROM hpp_barang WHERE cabang_id = ? AND barang_id = ? ORDER BY created_at DESC LIMIT 1', [cabangId, barangId]);
  return r ? Number(r.hpp) : null;
}

/** Admin pusat mengubah HPP satu barang di satu toko. Harus dipanggil di dalam transaksi. Stok tidak berubah. */
export async function ubahHppPusat(kon, { cabang_id, barang_id, hpp_baru }, adminId) {
  wajib(adalahUuid(cabang_id), 'Pilih toko');
  wajib(adalahUuid(barang_id), 'Barang wajib dipilih');
  wajib(await satu(kon, 'SELECT 1 AS ada FROM barang_cabang WHERE cabang_id = ? AND barang_id = ?', [cabang_id, barang_id]), 'Barang tidak dijual di toko ini', 404);
  bulat(hpp_baru, 'HPP', { min: 0 });
  const lama = await hppSekarang(kon, cabang_id, barang_id);
  wajib(lama !== hpp_baru, 'HPP baru sama dengan HPP sekarang.');
  const id = buatId();
  await simpanBaris(kon, null, 'hpp_barang', { id, cabang_id, barang_id, hpp: hpp_baru, ref_id: null, created_at: isoUtc() });
  await catatLog(kon, { cabangId: cabang_id, penggunaId: adminId, aksi: 'ubah_hpp', detail: { barang_id, hpp_lama: lama, hpp_baru, dari: 'pusat' } });
  return { id, hpp_lama: lama, hpp_baru };
}

export async function daftarUsulanHpp(kon, { status, cabang_id, batas = 200 } = {}) {
  const kondisi = [];
  const nilai = [];
  if (status) {
    wajib(STATUS.includes(status), 'status tidak dikenal');
    kondisi.push('u.status = ?');
    nilai.push(status);
  }
  if (cabang_id) {
    wajib(adalahUuid(cabang_id), 'cabang_id tidak valid');
    kondisi.push('u.cabang_id = ?');
    nilai.push(cabang_id);
  }
  const lim = Math.min(Math.max(Number.parseInt(batas, 10) || 200, 1), 500);
  return pilih(
    kon,
    'SELECT u.*, b.nama AS barang_nama, b.satuan, c.kode AS cabang_kode, c.nama AS cabang_nama,' +
      ' p.nama AS peminta_nama, m.nama AS pemutus_nama,' +
      ' (SELECT hj.harga FROM harga_jual hj WHERE hj.barang_id = u.barang_id AND (hj.cabang_id = u.cabang_id OR hj.cabang_id IS NULL)' +
      '  ORDER BY hj.berlaku_mulai DESC LIMIT 1) AS harga_eceran' +
      ' FROM usulan_hpp u JOIN barang b ON b.id = u.barang_id JOIN cabang c ON c.id = u.cabang_id' +
      ' LEFT JOIN pengguna p ON p.id = u.diminta_oleh LEFT JOIN pengguna m ON m.id = u.diputuskan_oleh' +
      (kondisi.length ? ` WHERE ${kondisi.join(' AND ')}` : '') +
      ' ORDER BY u.created_at DESC LIMIT ?',
    [...nilai, lim],
  );
}

/** Admin pusat menyetujui/menolak usulan HPP. Harus di dalam transaksi. Sudah diputuskan → galat 409. */
export async function putuskanUsulanHpp(kon, { id, setuju }, adminId) {
  wajib(adalahUuid(id), 'id usulan tidak valid');
  wajib(typeof setuju === 'boolean', 'setuju harus true atau false');
  const u = await satu(kon, 'SELECT * FROM usulan_hpp WHERE id = ? FOR UPDATE', [id]);
  wajib(u, 'Usulan tidak ditemukan', 404);
  if (u.status !== 'menunggu') {
    throw new GalatPengguna(`Usulan sudah ${u.status === 'disetujui' ? 'disetujui' : 'ditolak'} (${u.diputuskan_di === 'pusat' ? 'dari pusat' : 'di toko'}).`, 409);
  }
  const t = isoUtc();
  let hppBarangId = null;
  if (setuju) {
    hppBarangId = buatId();
    await simpanBaris(kon, null, 'hpp_barang', {
      id: hppBarangId, cabang_id: u.cabang_id, barang_id: u.barang_id, hpp: Number(u.hpp_baru), ref_id: u.id, created_at: t,
    });
  }
  await simpanBaris(kon, null, 'usulan_hpp', {
    id, cabang_id: u.cabang_id, status: setuju ? 'disetujui' : 'ditolak', diputuskan_oleh: adminId, diputuskan_di: 'pusat',
    diputuskan_pada: t, hpp_barang_id: hppBarangId,
  });
  await catatLog(kon, {
    cabangId: u.cabang_id,
    penggunaId: adminId,
    aksi: setuju ? 'usulan_hpp_disetujui' : 'usulan_hpp_ditolak',
    detail: { usulan_id: id, barang_id: u.barang_id, hpp_lama: u.hpp_lama, hpp_baru: Number(u.hpp_baru), dari: 'pusat' },
  });
  return { status: setuju ? 'disetujui' : 'ditolak', hpp_barang_id: hppBarangId };
}
