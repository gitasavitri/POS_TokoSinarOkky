// Ubah harga jual dan/atau HPP sekaligus dari Aplikasi Pusat (satu layar, satu transaksi database).
// Harga jual berlaku untuk semua toko; HPP hanya untuk toko yang dipilih (cabang_ids).
// HPP ditulis lebih dulu supaya pengecekan grosir > HPP memakai HPP yang baru.
import { satu } from './db.js';
import { hppSekarang, ubahHppPusat } from './hpp.js';
import { ubahHargaPusat } from './pusat.js';
import { GalatPengguna, adalahUuid, bulat, wajib } from './umum.js';

export async function ubahHargaDanHppPusat(kon, data, adminId) {
  const { barang_id, harga, grosir, alasan, hpp_baru, cabang_ids } = data;
  const ubahHarga = harga != null;
  const ubahHpp = hpp_baru != null;
  wajib(ubahHarga || ubahHpp, 'Isi harga jual atau HPP baru.');
  wajib(adalahUuid(barang_id), 'Barang wajib dipilih');

  const hasil = { harga_jual_id: null, hpp_diubah: [], hpp_dilewati: [], peringatan: [] };

  if (ubahHpp) {
    bulat(hpp_baru, 'HPP', { min: 0 });
    wajib(Array.isArray(cabang_ids) && cabang_ids.length > 0, 'Pilih toko untuk HPP baru.');
    wajib(cabang_ids.length <= 200 && new Set(cabang_ids).size === cabang_ids.length, 'Daftar toko tidak valid');
    for (const cabangId of cabang_ids) {
      wajib(adalahUuid(cabangId), 'cabang_id tidak valid');
      wajib(
        await satu(kon, 'SELECT 1 AS ada FROM barang_cabang WHERE cabang_id = ? AND barang_id = ?', [cabangId, barang_id]),
        'Barang tidak dijual di salah satu toko yang dipilih',
        404,
      );
    }
    for (const cabangId of cabang_ids) {
      const lama = await hppSekarang(kon, cabangId, barang_id);
      if (lama === hpp_baru) {
        hasil.hpp_dilewati.push(cabangId);
        continue;
      }
      await ubahHppPusat(kon, { cabang_id: cabangId, barang_id, hpp_baru }, adminId);
      hasil.hpp_diubah.push({ cabang_id: cabangId, hpp_lama: lama });
    }
    if (!ubahHarga && hasil.hpp_diubah.length === 0) throw new GalatPengguna('HPP baru sama dengan HPP sekarang di semua toko yang dipilih.');
  }

  if (ubahHarga) {
    const r = await ubahHargaPusat(kon, { barang_id, harga, grosir, alasan }, adminId);
    hasil.harga_jual_id = r.harga_jual_id;
    hasil.peringatan.push(...r.peringatan);
  } else if (ubahHpp) {
    const eceran = await satu(
      kon,
      'SELECT harga FROM harga_jual WHERE barang_id = ? AND cabang_id IS NULL ORDER BY berlaku_mulai DESC, created_at DESC LIMIT 1',
      [barang_id],
    );
    if (eceran && hpp_baru >= Number(eceran.harga)) hasil.peringatan.push(`HPP baru (Rp ${hpp_baru}) sama dengan atau di atas harga jual (Rp ${eceran.harga}).`);
  }
  return hasil;
}
