import 'package:pos_core/pos_core.dart';
import 'package:test/test.dart';

void main() {
  group('modal barang masuk', () {
    test('modal satu baris = jumlah × HPP', () {
      expect(modalBaris(jumlah: 4, hpp: 70500), 282000);
      expect(modalBaris(jumlah: 0, hpp: 70500), 0);
    });

    test('total nota = jumlah semua baris', () {
      final baris = [
        (jumlah: 4, hpp: 70500),
        (jumlah: 4, hpp: 71000),
        (jumlah: 5, hpp: 78500),
      ];
      expect(totalModal(baris), 282000 + 284000 + 392500);
      expect(totalModal(baris), 958500);
    });

    test('nota kosong = 0', () {
      expect(totalModal(const []), 0);
    });

    test('hasilnya bilangan bulat rupiah, nilai besar tidak meluap', () {
      expect(totalModal([(jumlah: 99999, hpp: 9999999)]), 99999 * 9999999);
    });

    test('jumlah atau HPP negatif ditolak', () {
      expect(() => modalBaris(jumlah: -1, hpp: 1000), throwsArgumentError);
      expect(() => modalBaris(jumlah: 1, hpp: -1000), throwsArgumentError);
    });
  });
}
