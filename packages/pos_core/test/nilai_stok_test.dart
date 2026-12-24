import 'package:pos_core/pos_core.dart';
import 'package:test/test.dart';

void main() {
  group('nilai stok toko', () {
    test('jumlah stok × HPP semua barang', () {
      final r = hitungNilaiStok([
        (stok: 8, hpp: 2150),
        (stok: 10, hpp: 16361),
        (stok: 1, hpp: 500),
      ]);
      expect(r.nilai, 8 * 2150 + 10 * 16361 + 500);
      expect(r.jenisBerstok, 3);
      expect(r.tanpaHpp, 0);
    });

    test('stok nol atau minus tidak dihitung', () {
      final r = hitungNilaiStok([(stok: 0, hpp: 1000), (stok: -3, hpp: 1000), (stok: 2, hpp: 1000)]);
      expect(r.nilai, 2000);
      expect(r.jenisBerstok, 1);
    });

    test('barang berstok tanpa HPP ditandai, tidak dihitung', () {
      final r = hitungNilaiStok([(stok: 5, hpp: null), (stok: 5, hpp: 0), (stok: 5, hpp: 1000)]);
      expect(r.nilai, 5000);
      expect(r.jenisBerstok, 3);
      expect(r.tanpaHpp, 2);
    });

    test('tidak ada barang = 0', () {
      final r = hitungNilaiStok(const []);
      expect((r.nilai, r.jenisBerstok, r.tanpaHpp), (0, 0, 0));
    });
  });
}
