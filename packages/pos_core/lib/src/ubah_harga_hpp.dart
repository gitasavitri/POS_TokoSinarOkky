/// Layar "Ubah harga & HPP" di Aplikasi Pusat (24 Des 2026): harga jual (semua toko) dan HPP (toko terpilih) dalam satu simpan.
/// Aturan di sini hanya pengecekan awal sebelum kirim; server tetap yang memutuskan (HPP ditulis dulu, lalu harga, satu transaksi).
library;

import 'harga.dart';

/// Alasan ubah harga tanpa barang masuk. Dipakai Aplikasi Toko dan Aplikasi Pusat (dropdown, bukan teks bebas).
const alasanUbahHarga = [
  'Harga dari supplier naik',
  'Harga dari supplier turun',
  'Promo',
  'Harga sebelumnya salah',
  'Lainnya',
];

/// Apa yang akan dikirim dari layar Ubah harga & HPP, atau [galat] kalau belum boleh dikirim.
/// [ubahHarga] dan [ubahHpp] tetap terisi walau ada galat, supaya layar tahu isian mana yang perlu ditampilkan (mis. alasan).
class RencanaUbahHargaHpp {
  const RencanaUbahHargaHpp({this.ubahHarga = false, this.ubahHpp = false, this.galat});
  final bool ubahHarga;
  final bool ubahHpp;
  final String? galat;
}

bool _samaGrosir(List<TingkatGrosir> a, List<TingkatGrosir> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Harga dianggap berubah kalau eceran atau tingkat grosir beda dari harga pusat sekarang.
/// [eceran] <= 0 berarti kolom kosong. HPP dianggap berubah kalau [hppBaru] diisi (null = kosong).
/// Alasan wajib hanya kalau harga berubah. Grosir dicek terhadap [hppBaru] kalau ada, kalau tidak terhadap [hppTertinggi];
/// angka HPP toko lain tidak diketahui di sini, jadi pengecekan akhir ada di server.
RencanaUbahHargaHpp rencanaUbahHargaHpp({
  required int? eceranLama,
  required List<TingkatGrosir> grosirLama,
  required int eceran,
  required List<TingkatGrosir> grosir,
  required String? alasan,
  required int? hppBaru,
  required int jumlahTokoHpp,
  required int? hppTertinggi,
}) {
  if (eceran <= 0 && eceranLama != null) return const RencanaUbahHargaHpp(galat: 'Isi harga jual.');
  final ubahHarga = eceran > 0 && (eceranLama != eceran || !_samaGrosir(grosirLama, grosir));
  final ubahHpp = hppBaru != null;
  RencanaUbahHargaHpp tolak(String galat) => RencanaUbahHargaHpp(ubahHarga: ubahHarga, ubahHpp: ubahHpp, galat: galat);
  if (!ubahHarga && !ubahHpp) return tolak('Belum ada yang diubah.');

  if (ubahHpp) {
    if (hppBaru < 0) return tolak('HPP tidak boleh minus.');
    if (jumlahTokoHpp <= 0) return tolak('Pilih minimal satu toko untuk HPP baru.');
  }
  if (ubahHarga) {
    final hpp = hppBaru ?? hppTertinggi;
    final salah = periksaTingkatGrosir(eceran: eceran, hpp: hpp, tingkat: grosir);
    if (salah.isNotEmpty) return tolak('Tingkat ${salah.keys.first + 1}: ${salah.values.first}');
    if (alasan == null || alasan.trim().isEmpty) return tolak('Pilih alasan perubahan harga.');
  }
  return RencanaUbahHargaHpp(ubahHarga: ubahHarga, ubahHpp: ubahHpp);
}
