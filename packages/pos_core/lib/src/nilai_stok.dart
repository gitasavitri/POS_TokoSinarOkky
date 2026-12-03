import 'modal.dart';

/// Nilai seluruh stok toko pada HPP rata-rata saat ini (perkiraan modal yang tertanam di barang).
class NilaiStok {
  const NilaiStok({required this.nilai, required this.jenisBerstok, required this.tanpaHpp});

  /// Jumlah stok × HPP semua barang yang stoknya > 0 dan punya HPP, rupiah bulat.
  final int nilai;

  /// Banyak jenis barang yang stoknya > 0.
  final int jenisBerstok;

  /// Barang berstok yang belum punya HPP (kosong atau 0), jadi tidak ikut dihitung.
  final int tanpaHpp;
}

/// Menghitung [NilaiStok]. Stok ≤ 0 diabaikan (stok minus bukan uang yang tertanam).
NilaiStok hitungNilaiStok(Iterable<({int stok, int? hpp})> barang) {
  var nilai = 0;
  var jenis = 0;
  var tanpa = 0;
  for (final b in barang) {
    if (b.stok <= 0) continue;
    jenis++;
    final h = b.hpp;
    if (h == null || h <= 0) {
      tanpa++;
      continue;
    }
    nilai += modalBaris(jumlah: b.stok, hpp: h);
  }
  return NilaiStok(nilai: nilai, jenisBerstok: jenis, tanpaHpp: tanpa);
}
