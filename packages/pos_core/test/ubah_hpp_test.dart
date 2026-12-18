import 'package:pos_core/pos_core.dart';
import 'package:test/test.dart';

void main() {
  group('hppPerluPersetujuan', () {
    test('kasir perlu persetujuan, SPV dan Admin langsung berlaku', () {
      expect(hppPerluPersetujuan(Peran.kasir), isTrue);
      expect(hppPerluPersetujuan(Peran.spv), isFalse);
      expect(hppPerluPersetujuan(Peran.admin), isFalse);
    });
  });

  group('alasanHppTidakValid', () {
    test('HPP minus ditolak', () {
      expect(alasanHppTidakValid(hppBaru: -1, hppLama: 16200), isNotNull);
    });
    test('HPP sama dengan yang sekarang ditolak', () {
      expect(alasanHppTidakValid(hppBaru: 16200, hppLama: 16200), isNotNull);
    });
    test('HPP 0 boleh (barang hadiah)', () {
      expect(alasanHppTidakValid(hppBaru: 0, hppLama: 16200), isNull);
    });
    test('HPP berbeda boleh, juga kalau belum pernah punya HPP', () {
      expect(alasanHppTidakValid(hppBaru: 16800, hppLama: 16200), isNull);
      expect(alasanHppTidakValid(hppBaru: 16800, hppLama: null), isNull);
    });
  });

  group('peringatanHppBaru', () {
    test('di atas harga jual: rugi', () {
      expect(peringatanHppBaru(hppBaru: 18000, hargaEceran: 17500), contains('rugi'));
    });
    test('sama dengan harga jual: tidak ada untung', () {
      expect(peringatanHppBaru(hppBaru: 17500, hargaEceran: 17500), contains('tidak ada untung'));
    });
    test('di bawah harga jual atau harga belum ada: tanpa peringatan', () {
      expect(peringatanHppBaru(hppBaru: 16800, hargaEceran: 17500), isNull);
      expect(peringatanHppBaru(hppBaru: 16800, hargaEceran: null), isNull);
    });
  });
}
