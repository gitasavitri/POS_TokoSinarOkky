/// Ubah HPP tanpa barang masuk (18 Des 2026, permintaan pemilik).
/// SPV/Admin: langsung berlaku. Kasir: usulan yang menunggu SPV/Admin (sama seperti usulan harga).
library;

import 'akses.dart';

/// Kasir tidak boleh mengubah HPP langsung; ia membuat usulan. SPV/Admin langsung berlaku.
bool hppPerluPersetujuan(Peran peran) => !bolehMenyetujui(peran);

/// Pesan galat kalau HPP baru tidak boleh dipakai; null kalau boleh.
/// HPP baru boleh 0 (barang gratis/hadiah), tidak boleh minus, dan harus beda dari HPP sekarang.
String? alasanHppTidakValid({required int hppBaru, required int? hppLama}) {
  if (hppBaru < 0) return 'HPP tidak boleh minus.';
  if (hppLama != null && hppBaru == hppLama) return 'HPP baru sama dengan HPP sekarang.';
  return null;
}

/// Peringatan untuk yang memutuskan (bukan larangan): HPP baru sama dengan atau di atas harga jual eceran,
/// jadi barang dijual rugi atau tanpa untung. Null kalau tidak ada masalah atau harga belum ada.
String? peringatanHppBaru({required int hppBaru, required int? hargaEceran}) {
  if (hargaEceran == null || hargaEceran <= 0) return null;
  if (hppBaru > hargaEceran) return 'HPP baru di atas harga jual: barang dijual rugi.';
  if (hppBaru == hargaEceran) return 'HPP baru sama dengan harga jual: tidak ada untung.';
  return null;
}
