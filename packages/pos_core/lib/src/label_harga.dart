/// Label harga rak: nama barang dan harga saja, huruf besar (dicetak di printer struk 58 mm atau PDF).
library;

import 'struk.dart';
import 'uang.dart';

/// Satu label: nama barang dan harga jual eceran (rupiah bulat).
class LabelHarga {
  const LabelHarga({required this.nama, required this.harga});
  final String nama;
  final int harga;
}

/// Kelipatan lebar huruf terbesar (maks. [maks]) yang membuat [teks] muat dalam satu baris kertas.
int skalaMuat(String teks, {int maks = 3}) {
  final panjang = teks.isEmpty ? 1 : teks.length;
  final s = lebarStruk ~/ panjang;
  return s.clamp(1, maks);
}

/// Susun satu label (desain A, polos): nama di atas (huruf 2× lebar, maks. 2 baris), harga paling besar di bawah.
///
/// - Harga: huruf 3× kalau muat (sampai 10 karakter, mis. `Rp 100.000`), kalau lebih panjang turun ke 2×
///   (sampai 16 karakter, mis. `Rp 1.250.000`), dan 1× kalau masih panjang.
/// - Nama: 2× lebar (16 karakter per baris). Kalau lebih dari 2 baris, 1× lebar (32 per baris) berhuruf tinggi ganda.
///   Kalau masih lebih dari 2 baris, dipotong jadi 2 baris.
List<BarisStruk> susunLabelHarga(LabelHarga label) {
  final b = <BarisStruk>[];
  var skala = 2;
  var baris = bungkus(label.nama, lebarStruk ~/ skala);
  if (baris.length > 2) {
    skala = 1;
    baris = bungkus(label.nama, lebarStruk);
  }
  if (baris.length > 2) baris = baris.sublist(0, 2);
  for (final l in baris) {
    b.add(BarisStruk(l, rata: Rata.tengah, tebal: true, skalaLebar: skala, skalaTinggi: 2));
  }
  b.add(const BarisStruk(''));
  final harga = formatRupiah(label.harga);
  final s = skalaMuat(harga);
  b.add(BarisStruk(harga, rata: Rata.tengah, tebal: true, skalaLebar: s, skalaTinggi: s));
  return b;
}
