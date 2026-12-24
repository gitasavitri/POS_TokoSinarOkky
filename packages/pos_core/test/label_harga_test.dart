import 'package:pos_core/pos_core.dart';
import 'package:test/test.dart';

void main() {
  group('skala huruf harga', () {
    test('harga ribuan dan ratusan ribu memakai huruf 3x', () {
      expect(skalaMuat('Rp 18.000'), 3);
      expect(skalaMuat('Rp 100.000'), 3); // 10 karakter × 3 = 30 ≤ 32
      expect(skalaMuat('Rp 999.000'), 3);
    });
    test('harga jutaan turun ke 2x, puluhan juta tetap 2x', () {
      expect(skalaMuat('Rp 1.250.000'), 2); // 12 × 2 = 24
      expect(skalaMuat('Rp 12.500.000'), 2); // 13 × 2 = 26
    });
    test('sangat panjang turun ke 1x, tidak pernah 0', () {
      expect(skalaMuat('Rp 1.234.567.890.123'), 1);
      expect(skalaMuat('x' * 50), 1);
      expect(skalaMuat(''), 3);
    });
  });

  group('susunLabelHarga', () {
    test('nama pendek: 1 baris nama 2x lebar + baris kosong + harga 3x', () {
      final b = susunLabelHarga(const LabelHarga(nama: 'Gula Pasir 1 kg', harga: 17500));
      expect(b.map((x) => x.teks), ['Gula Pasir 1 kg', '', 'Rp 17.500']);
      expect(b.first.skalaLebar, 2);
      expect(b.first.skalaTinggi, 2);
      expect(b.first.rata, Rata.tengah);
      expect(b.last.skalaLebar, 3);
      expect(b.last.skalaTinggi, 3);
      expect(b.last.tebal, isTrue);
    });

    test('nama dibungkus per 16 karakter dan tidak melebihi lebar kertas', () {
      final b = susunLabelHarga(const LabelHarga(nama: 'Minyak Goreng Curah 1 L', harga: 18000));
      expect(b.map((x) => x.teks).toList(), ['Minyak Goreng', 'Curah 1 L', '', 'Rp 18.000']);
      for (final l in b) {
        expect(l.teks.length * l.skalaLebar <= lebarStruk, isTrue, reason: l.teks);
      }
    });

    test('nama panjang: lebih dari 2 baris di 2x → pakai 1x lebar, paling banyak 2 baris', () {
      final b = susunLabelHarga(const LabelHarga(nama: 'Mie Instan Goreng Spesial Rasa Ayam Bawang Pedas Jumbo', harga: 3500));
      final nama = b.where((x) => x.teks.isNotEmpty && !x.teks.startsWith('Rp')).toList();
      expect(nama.length, lessThanOrEqualTo(2));
      expect(nama.every((x) => x.skalaLebar == 1 && x.skalaTinggi == 2), isTrue);
      expect(nama.every((x) => x.teks.length <= lebarStruk), isTrue);
    });

    test('harga ratusan ribu 3x, jutaan 2x', () {
      expect(susunLabelHarga(const LabelHarga(nama: 'Beras', harga: 100000)).last.skalaLebar, 3);
      expect(susunLabelHarga(const LabelHarga(nama: 'Dispenser', harga: 1250000)).last.skalaLebar, 2);
    });

    test('baris harga selalu muat dalam satu baris kertas', () {
      for (final h in [0, 500, 3500, 18000, 100000, 999000, 1250000, 25000000, 999999999]) {
        final l = susunLabelHarga(LabelHarga(nama: 'Barang', harga: h)).last;
        expect(l.teks.length * l.skalaLebar <= lebarStruk, isTrue, reason: 'harga $h');
      }
    });

    test('nama tanpa karakter ASCII aman dicetak (diganti teksAman)', () {
      final b = susunLabelHarga(const LabelHarga(nama: 'Kopi — Susu × 2', harga: 2500));
      expect(b.first.teks, 'Kopi - Susu x 2');
    });
  });

  group('byte ESC/POS ukuran huruf', () {
    test('skala 3x3 = GS ! 0x22, 2x2 = 0x11, tinggi saja 1x2 = 0x01', () {
      expect(EscPos().ukuran(3, 3).bytes, [0x1D, 0x21, 0x22]);
      expect(EscPos().ukuran(2, 2).bytes, [0x1D, 0x21, 0x11]);
      expect(EscPos().ukuran(1, 2).bytes, [0x1D, 0x21, 0x01]);
    });

    test('cetakBaris memakai ukuran skala, dan baris biasa tetap seperti dulu', () {
      final b = cetakBaris(const [
        BarisStruk('A', skalaLebar: 3, skalaTinggi: 3),
        BarisStruk('B', besar: true),
      ]);
      // ESC @ ... GS ! 0x22 ... 'A' ... GS ! 0x01 ... 'B'
      final tengah = b.toList();
      final i = _cari(tengah, [0x1D, 0x21, 0x22]);
      final j = _cari(tengah, [0x1D, 0x21, 0x01]);
      expect(i, greaterThan(0));
      expect(j, greaterThan(i));
    });

    test('struk lama tidak berubah: besar saja tetap GS ! 0x01', () {
      final b = cetakBaris(const [BarisStruk('TOKO', besar: true)]).toList();
      expect(_cari(b, [0x1D, 0x21, 0x01]), greaterThan(0));
      expect(_cari(b, [0x1D, 0x21, 0x22]), -1);
    });

    test('label dicetak lalu kertas dimajukan dan dipotong satu per satu', () {
      final satu = cetakBaris(susunLabelHarga(const LabelHarga(nama: 'Gula', harga: 17500)), majuAkhir: 4, potongKertas: true).toList();
      expect(_cari(satu, [0x1D, 0x56, 0x42, 0x00]), greaterThan(0));
      expect(_cari(satu, [0x1B, 0x64, 4]), greaterThan(0));
    });
  });

  group('izin cetak label', () {
    test('kasir tidak, SPV dan Admin ya', () {
      expect(aksesUntuk(Peran.kasir, Izin.cetakLabelHarga), Akses.tidak);
      expect(aksesUntuk(Peran.spv, Izin.cetakLabelHarga), Akses.ya);
      expect(aksesUntuk(Peran.admin, Izin.cetakLabelHarga), Akses.ya);
    });
  });
}

int _cari(List<int> data, List<int> pola) {
  for (var i = 0; i <= data.length - pola.length; i++) {
    var cocok = true;
    for (var k = 0; k < pola.length; k++) {
      if (data[i + k] != pola[k]) {
        cocok = false;
        break;
      }
    }
    if (cocok) return i;
  }
  return -1;
}
