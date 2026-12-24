import 'package:pos_core/pos_core.dart';
import 'package:test/test.dart';

const _lama = [TingkatGrosir(minQty: 10, harga: 17000)];

RencanaUbahHargaHpp _rencana({
  int? eceranLama = 18000,
  List<TingkatGrosir> grosirLama = _lama,
  int eceran = 18000,
  List<TingkatGrosir> grosir = _lama,
  String? alasan,
  int? hppBaru,
  int jumlahToko = 2,
  int? hppTertinggi = 16200,
}) =>
    rencanaUbahHargaHpp(
      eceranLama: eceranLama,
      grosirLama: grosirLama,
      eceran: eceran,
      grosir: grosir,
      alasan: alasan,
      hppBaru: hppBaru,
      jumlahTokoHpp: jumlahToko,
      hppTertinggi: hppTertinggi,
    );

void main() {
  test('daftar alasan: lima pilihan, tidak ada yang kembar atau kosong', () {
    expect(alasanUbahHarga, hasLength(5));
    expect(alasanUbahHarga.toSet(), hasLength(5));
    expect(alasanUbahHarga.every((a) => a.trim().isNotEmpty), isTrue);
  });

  test('tidak ada yang berubah → belum bisa disimpan', () {
    expect(_rencana().galat, 'Belum ada yang diubah.');
  });

  test('HPP saja: tanpa alasan, harga tidak dikirim', () {
    final r = _rencana(hppBaru: 16800);
    expect(r.galat, isNull);
    expect(r.ubahHpp, isTrue);
    expect(r.ubahHarga, isFalse);
  });

  test('harga berubah: alasan wajib; grosir ikut dicek', () {
    expect(_rencana(eceran: 19000).galat, 'Pilih alasan perubahan harga.');
    expect(_rencana(eceran: 19000, alasan: '  ').galat, 'Pilih alasan perubahan harga.');
    final ok = _rencana(eceran: 19000, alasan: 'Promo');
    expect(ok.galat, isNull);
    expect(ok.ubahHarga, isTrue);
    expect(ok.ubahHpp, isFalse);
    final grosirSalah = _rencana(eceran: 19000, grosir: const [TingkatGrosir(minQty: 10, harga: 15000)], alasan: 'Promo');
    expect(grosirSalah.galat, startsWith('Tingkat 1:'));
    expect(grosirSalah.ubahHarga, isTrue, reason: 'penanda tetap terisi walau ada galat, supaya kolom alasan tetap tampil');
    expect(_rencana(eceran: 19000).ubahHarga, isTrue);
  });

  test('grosir saja yang berubah juga dianggap harga berubah', () {
    final r = _rencana(grosir: const [TingkatGrosir(minQty: 10, harga: 17500)], alasan: 'Promo');
    expect(r.galat, isNull);
    expect(r.ubahHarga, isTrue);
  });

  test('harga dan HPP bersamaan: grosir dicek terhadap HPP baru', () {
    final salah = _rencana(eceran: 19000, alasan: 'Promo', hppBaru: 17500);
    expect(salah.galat, startsWith('Tingkat 1:'), reason: 'grosir 17.000 tidak lebih besar dari HPP baru 17.500');
    final ok = _rencana(eceran: 19000, alasan: 'Promo', hppBaru: 16800);
    expect(ok.galat, isNull);
    expect(ok.ubahHarga && ok.ubahHpp, isTrue);
  });

  test('HPP: tidak minus, wajib ada toko terpilih; 0 boleh', () {
    expect(_rencana(hppBaru: -1).galat, 'HPP tidak boleh minus.');
    expect(_rencana(hppBaru: 16800, jumlahToko: 0).galat, 'Pilih minimal satu toko untuk HPP baru.');
    expect(_rencana(hppBaru: 0).galat, isNull);
  });

  test('barang belum punya harga: kolom kosong + tanpa HPP = belum ada yang diubah; harga pertama butuh alasan', () {
    expect(_rencana(eceranLama: null, grosirLama: const [], eceran: 0, grosir: const []).galat, 'Belum ada yang diubah.');
    expect(_rencana(eceranLama: null, grosirLama: const [], eceran: 18000, grosir: const []).galat, 'Pilih alasan perubahan harga.');
  });

  test('kolom harga dikosongkan padahal sudah ada harga → ditolak', () {
    expect(_rencana(eceran: 0, hppBaru: 16800).galat, 'Isi harga jual.');
  });
}
