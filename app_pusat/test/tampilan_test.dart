// Uji layar Aplikasi Pusat dengan server palsu, ukuran 1366×768.
// Gambar layar: GAMBAR=1 flutter test test/tampilan_test.dart --update-goldens  (hasil di test/gambar/, tidak ikut git)

import 'dart:io';

import 'package:app_pusat/data/model.dart';
import 'package:app_pusat/layanan/sesi.dart';
import 'package:app_pusat/ui/akar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_core/pos_core.dart';
import 'package:pos_ui/pos_ui.dart';

import 'api_palsu.dart';

final _gambar = Platform.environment['GAMBAR'] == '1';

Future<void> _muatHuruf() async {
  Future<void> muat(String keluarga, List<String> berkas) async {
    final l = FontLoader(keluarga);
    for (final b in berkas) {
      l.addFont(Future.value(ByteData.sublistView(File(b).readAsBytesSync())));
    }
    await l.load();
  }

  await muat('PlusJakartaSans', [for (final w in ['400Regular', '500Medium', '600SemiBold', '700Bold', '800ExtraBold']) 'assets/fonts/PlusJakartaSans_$w.ttf']);
  await muat('JetBrainsMono', ['assets/fonts/JetBrainsMono_400Regular.ttf', 'assets/fonts/JetBrainsMono_700Bold.ttf']);
  final root = Platform.environment['FLUTTER_ROOT'];
  final ikon = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (root != null && ikon.existsSync()) await muat('MaterialIcons', [ikon.path]);
}

Future<(Sesi, ApiPalsu)> _pasang(WidgetTester t, {bool masuk = true}) async {
  t.view.physicalSize = const Size(1366, 768);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final api = ApiPalsu();
  final lokal = PengaturanLokal.memori();
  await lokal.simpanAlamatServer('https://pos.contoh.test');
  final sesi = Sesi(lokal: lokal, buatApi: (_) => api);
  if (masuk) await sesi.masuk('admin.contoh', 'sandi-contoh-1', '123456');
  await t.pumpWidget(RepaintBoundary(key: const ValueKey('layar'), child: AplikasiPusat(sesi: sesi)));
  await t.pump(const Duration(milliseconds: 300));
  await t.pump(const Duration(milliseconds: 300));
  return (sesi, api);
}

Future<void> _foto(WidgetTester t, String nama) async {
  expect(t.takeException(), isNull, reason: 'galat tampilan di $nama');
  if (_gambar) await expectLater(find.byKey(const ValueKey('layar')), matchesGoldenFile('gambar/$nama.png'));
}

/// Ikon menu (bukan teks yang sama di kartu angka).
Finder _ubin(MenuPusat m) => find.descendant(of: find.byType(UbinMenu), matching: find.text(m.label));

void main() {
  setUpAll(_muatHuruf);

  testWidgets('alamat server: wajib https', (t) async {
    t.view.physicalSize = const Size(1366, 768);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final sesi = Sesi(lokal: PengaturanLokal.memori(), buatApi: (_) => ApiPalsu());
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('layar'), child: AplikasiPusat(sesi: sesi)));
    await t.enterText(find.byType(TextField), 'http://pos.contoh.test');
    await t.tap(find.text('Simpan & periksa'));
    await t.pump();
    expect(find.textContaining('https://'), findsWidgets);
    expect(sesi.server, isNull);
    await _foto(t, '00-server');
  });

  testWidgets('masuk: salah kode ditolak, benar masuk ke ringkasan', (t) async {
    final (sesi, _) = await _pasang(t, masuk: false);
    await _foto(t, '01-masuk');
    final isian = find.byType(TextField);
    await t.enterText(isian.at(0), 'admin.contoh');
    await t.enterText(isian.at(1), 'sandi-contoh-1');
    await t.enterText(isian.at(2), '000000');
    await t.tap(find.text('Masuk').last);
    await t.pump();
    expect(find.text('Nama pengguna, kata sandi, atau kode tidak cocok'), findsOneWidget);
    await t.enterText(isian.at(1), 'sandi-contoh-1');
    await t.enterText(isian.at(2), '123456');
    await t.tap(find.text('Masuk').last);
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(sesi.admin?.nama, 'Admin Contoh');
    expect(find.text('KANTOR PUSAT'), findsOneWidget);
    expect(find.text('Ringkasan semua toko'), findsWidgets);
    await sesi.keluar();
  });

  testWidgets('menu ikon: ringkasan hari ini + toko yang tidak mengirim data', (t) async {
    final (sesi, _) = await _pasang(t);
    expect(find.text('KANTOR PUSAT'), findsOneWidget);
    expect(find.text('Rp 3.805.000'), findsOneWidget);
    for (final m in MenuPusat.values) {
      expect(_ubin(m), findsOneWidget);
    }
    await _foto(t, '09-menu');
    await sesi.keluar();
  });

  for (final m in MenuPusat.values) {
    testWidgets('layar ${m.label}', (t) async {
      final (sesi, _) = await _pasang(t);
      await t.tap(_ubin(m));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('KANTOR PUSAT'), findsNothing);
      await _foto(t, '1${m.index}-${m.name}');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('KANTOR PUSAT'), findsOneWidget, reason: 'Esc kembali ke menu');
      await sesi.keluar();
    });
  }

  testWidgets('ringkasan: angka per toko tampil, toko yang belum kirim data ditandai', (t) async {
    final (sesi, _) = await _pasang(t);
    await t.tap(_ubin(MenuPusat.ringkasan));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Rp 3.805.000'), findsOneWidget);
    expect(find.text('A01 · Contoh Satu'), findsOneWidget);
    expect(find.text('Belum pernah'), findsOneWidget);
    expect(find.text('5 jam lalu'), findsOneWidget);
    await sesi.keluar();
  });

  Future<Finder> bukaDialogHarga(WidgetTester t) async {
    await t.tap(_ubin(MenuPusat.barang));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Gula Pasir 1 kg'));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    return find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
  }

  testWidgets('harga pusat: grosir di bawah HPP ditolak sebelum dikirim; alasan dropdown wajib; yang benar terkirim', (t) async {
    final (sesi, api) = await _pasang(t);
    final isian = await bukaDialogHarga(t);
    expect(find.text('Ubah harga & HPP'), findsOneWidget);
    expect(find.byKey(const ValueKey('alasan')), findsNothing, reason: 'alasan baru muncul kalau harga berubah');
    // grosir tersembunyi sampai dibuka. Isian: 0 harga jual, 1 min qty, 2 harga grosir, 3 HPP baru
    await t.tap(find.byKey(const ValueKey('atur-grosir')));
    await t.pump();
    await t.enterText(isian.at(0), '18000');
    await t.enterText(isian.at(2), '16000');
    await t.pump();
    expect(find.byKey(const ValueKey('alasan')), findsOneWidget);
    if (_gambar) await _foto(t, '30-dialog-harga');
    await t.tap(find.text('Simpan'));
    await t.pump();
    expect(find.textContaining('Tingkat 1'), findsOneWidget);
    expect(api.hargaHppTerkirim, isEmpty);

    await t.enterText(isian.at(2), '17500');
    await t.tap(find.text('Simpan'));
    await t.pump();
    expect(find.textContaining('Pilih alasan'), findsOneWidget);
    expect(api.hargaHppTerkirim, isEmpty);

    await t.tap(find.byKey(const ValueKey('alasan')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Harga dari supplier naik').last);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Simpan'));
    await t.pump(const Duration(milliseconds: 300));
    final k = api.hargaHppTerkirim.single;
    expect(k.eceran, 18000);
    expect(k.grosir!.single, const TingkatGrosir(minQty: 10, harga: 17500));
    expect(k.alasan, 'Harga dari supplier naik');
    expect(k.hppBaru, isNull);
    expect(k.cabangIds, isNull);
    await sesi.keluar();
  });

  testWidgets('harga pusat: HPP saja tanpa alasan, toko dipilih lewat centang; tanpa toko ditolak', (t) async {
    final (sesi, api) = await _pasang(t);
    api.dijualDi.addAll({'c2': true, 'c3': true});
    await bukaDialogHarga(t);
    expect(find.text('Semua toko (3)'), findsOneWidget);
    await t.tap(find.text('Simpan'));
    await t.pump();
    expect(find.text('Belum ada yang diubah.'), findsOneWidget);

    await t.enterText(find.byKey(const ValueKey('hpp-baru')), '16800');
    await t.pump();
    expect(find.byKey(const ValueKey('alasan')), findsNothing, reason: 'HPP saja tidak butuh alasan');
    await t.tap(find.byKey(const ValueKey('pilih-toko')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('toko-c2')));
    await t.pump();
    expect(find.text('2 dari 3 toko'), findsOneWidget);
    if (_gambar) await _foto(t, '31-dialog-hpp-pilih-toko');

    await t.tap(find.byKey(const ValueKey('pilih-semua-toko'))); // semua terpilih lagi → tekan lagi = kosongkan
    await t.pump();
    await t.tap(find.byKey(const ValueKey('pilih-semua-toko')));
    await t.pump();
    await t.tap(find.text('Simpan'));
    await t.pump();
    expect(find.text('Pilih minimal satu toko untuk HPP baru.'), findsOneWidget);
    expect(api.hargaHppTerkirim, isEmpty);

    await t.tap(find.byKey(const ValueKey('pilih-semua-toko')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('toko-c2')));
    await t.pump();
    await t.tap(find.text('Simpan'));
    await t.pump(const Duration(milliseconds: 300));
    final k = api.hargaHppTerkirim.single;
    expect(k.hppBaru, 16800);
    expect(k.cabangIds, ['c1', 'c3']);
    expect(k.eceran, isNull, reason: 'harga tidak berubah, jadi tidak dikirim');
    expect(k.alasan, isNull);
    await sesi.keluar();
  });

  testWidgets('toko & perangkat: salin daftar barang dari toko lain ke toko baru (I)', (t) async {
    final (sesi, api) = await _pasang(t);
    await t.tap(_ubin(MenuPusat.toko));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const ValueKey('salin-barang-c3')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300)); // animasi dialog
    expect(find.text('Salin daftar barang ke C03 · Contoh Tiga'), findsOneWidget);
    expect(find.textContaining('STOK TIDAK IKUT'), findsOneWidget);
    await _foto(t, '40-salin-daftar-barang');
    await t.tap(find.byKey(const ValueKey('salin-barang-ya')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(api.salinan.single, (ke: 'c3', dari: 'c1'));
    expect(find.textContaining('120 barang ditambahkan ke daftar toko C03'), findsOneWidget);
    await _foto(t, '41-salin-daftar-barang-selesai');

    await t.tap(find.byKey(const ValueKey('salin-barang-c3')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const ValueKey('salin-dari')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Semua barang (dari semua toko)').last);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const ValueKey('salin-barang-ya')));
    await t.pump(const Duration(milliseconds: 300));
    expect(api.salinan.last, (ke: 'c3', dari: null), reason: 'semua barang = tanpa toko asal');
    await sesi.keluar();
  });

  testWidgets('persetujuan harga: Admin pusat menyetujui usulan kasir; usulan yang sudah diputuskan di toko ditolak server', (t) async {
    UsulanHargaPusat usulan(String id, String barang, int baru) => UsulanHargaPusat(
          id: id, cabangId: 'c1', kodeCabang: 'A01', namaCabang: 'Contoh Satu', barangNama: barang, satuan: 'pak', hargaLama: 17500, hargaBaru: baru,
          grosir: const [TingkatGrosir(minQty: 10, harga: 14000)], hpp: 16200, alasan: 'Promo', peminta: 'Kasir Contoh', status: 'menunggu',
          dibuat: DateTime.now().toUtc(),
        );
    final (sesi, api) = await _pasang(t);
    api.usulanContoh.addAll([usulan('u1', 'Gula Pasir 1 kg', 14750), usulan('u2', 'Minyak Goreng 1 L', 15000)]);
    await t.tap(_ubin(MenuPusat.persetujuan));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Gula Pasir 1 kg'), findsWidgets);
    expect(find.textContaining('Turun 15,7%'), findsWidgets);
    expect(find.textContaining('di bawah atau sama dengan HPP'), findsOneWidget, reason: '14.750 ≤ HPP 16.200 diberi peringatan');
    await _foto(t, '50-persetujuan-harga');

    // Kirim ke WA: pesan terisi otomatis dari data usulan, WhatsApp dibuka dengan tautan wa.me.
    final dibuka = <String>[];
    pembukaTautanUji = (u) async => dibuka.add(u);
    addTearDown(() => pembukaTautanUji = null);
    await t.tap(find.byKey(const ValueKey('kirim-wa')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Barang: Gula Pasir 1 kg'), findsOneWidget);
    expect(find.textContaining('Toko: Contoh Satu (A01)'), findsOneWidget);
    await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Kirim ke WA')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(Uri.parse(dibuka.single).queryParameters['text'], contains('Diubah oleh: Kasir Contoh'));
    await t.pump(const Duration(seconds: 5));

    await t.ensureVisible(find.byKey(const ValueKey('setujui')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const ValueKey('setujui')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Setujui').last);
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(api.keputusan.single, (id: 'u1', setuju: true));
    expect(find.textContaining('Harga disetujui'), findsOneWidget);

    // u2 sudah diputuskan di toko lebih dulu → server menolak, pesan tampil, daftar dimuat ulang.
    final i = api.usulanContoh.indexWhere((u) => u.id == 'u2');
    final u2 = api.usulanContoh[i];
    await t.ensureVisible(find.byKey(const ValueKey('tolak')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const ValueKey('tolak')));
    await t.pump(const Duration(milliseconds: 300));
    api.usulanContoh[i] = UsulanHargaPusat(
      id: u2.id, cabangId: u2.cabangId, kodeCabang: u2.kodeCabang, namaCabang: u2.namaCabang, barangNama: u2.barangNama, satuan: u2.satuan,
      hargaLama: u2.hargaLama, hargaBaru: u2.hargaBaru, grosir: u2.grosir, hpp: u2.hpp, alasan: u2.alasan, peminta: u2.peminta,
      status: 'ditolak', dibuat: u2.dibuat, diputuskanDi: 'toko',
    );
    await t.tap(find.text('Tolak').last);
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Usulan sudah ditolak (di toko)'), findsOneWidget);
    expect(api.keputusan.length, 1, reason: 'keputusan kedua tidak tercatat');
    await sesi.keluar();
  });

  testWidgets('Stok per toko: Admin pusat mengubah HPP tanpa alasan dan tanpa stok; HPP sama ditolak sebelum dikirim', (t) async {
    final (sesi, api) = await _pasang(t);
    await t.tap(_ubin(MenuPusat.stok));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Gula Pasir 1 kg'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ubah-hpp-b1')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Ubah HPP Gula Pasir 1 kg'), findsOneWidget);
    expect(find.textContaining('Alasan'), findsNothing, reason: 'HPP tidak perlu alasan');
    expect(find.textContaining('Stok tidak berubah'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('simpan-hpp'))).onPressed, isNull, reason: 'belum diisi');
    await t.enterText(find.byKey(const ValueKey('hpp-baru')), '16200');
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const ValueKey('simpan-hpp')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('sama dengan HPP sekarang'), findsOneWidget);
    expect(api.hppDiubah, isEmpty);
    await t.enterText(find.byKey(const ValueKey('hpp-baru')), '16800');
    await t.pump(const Duration(milliseconds: 300));
    await _foto(t, '51-ubah-hpp');
    await t.tap(find.byKey(const ValueKey('simpan-hpp')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(api.hppDiubah.single, (cabangId: 'c1', barangId: 'b1', hppBaru: 16800));
    expect(find.textContaining('HPP Gula Pasir 1 kg disimpan'), findsOneWidget);
    await sesi.keluar();
  });

  testWidgets('persetujuan HPP: Admin pusat menyetujui usulan HPP kasir; usulan yang sudah diputuskan di toko ditolak server', (t) async {
    UsulanHppPusat usulan(String id, String barang, int baru) => UsulanHppPusat(
          id: id, cabangId: 'c1', kodeCabang: 'A01', namaCabang: 'Contoh Satu', barangNama: barang, satuan: 'pak', hppLama: 16200, hppBaru: baru,
          hargaEceran: 17500, peminta: 'Kasir Contoh', status: 'menunggu', dibuat: DateTime.now().toUtc(),
        );
    final (sesi, api) = await _pasang(t);
    api.usulanHppContoh.addAll([usulan('h1', 'Gula Pasir 1 kg', 16800), usulan('h2', 'Minyak Goreng 1 L', 18000)]);
    await t.tap(_ubin(MenuPusat.persetujuan));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('HPP'));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Gula Pasir 1 kg'), findsOneWidget);
    expect(find.textContaining('barang dijual rugi'), findsOneWidget, reason: 'HPP 18.000 di atas harga jual 17.500');
    await _foto(t, '52-persetujuan-hpp');

    await t.tap(find.byKey(const ValueKey('setuju-hpp-h1')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Setujui').last);
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(api.keputusanHpp.single, (id: 'h1', setuju: true));
    expect(find.textContaining('HPP disetujui'), findsOneWidget);

    // h2 sudah diputuskan di toko lebih dulu → server menolak, pesan tampil.
    final i = api.usulanHppContoh.indexWhere((u) => u.id == 'h2');
    final h2 = api.usulanHppContoh[i];
    await t.tap(find.byKey(const ValueKey('tolak-hpp-h2')));
    await t.pump(const Duration(milliseconds: 300));
    api.usulanHppContoh[i] = UsulanHppPusat(
      id: h2.id, cabangId: h2.cabangId, kodeCabang: h2.kodeCabang, namaCabang: h2.namaCabang, barangNama: h2.barangNama, satuan: h2.satuan,
      hppLama: h2.hppLama, hppBaru: h2.hppBaru, hargaEceran: h2.hargaEceran, peminta: h2.peminta, status: 'ditolak', dibuat: h2.dibuat, diputuskanDi: 'toko',
    );
    await t.tap(find.text('Tolak').last);
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Usulan sudah ditolak (di toko)'), findsOneWidget);
    expect(api.keputusanHpp.length, 1, reason: 'keputusan kedua tidak tercatat');
    await sesi.keluar();
  });

  testWidgets('Barang masuk dari pusat: pilih toko, isi seperti di kasir, salah isian tidak terkirim; yang benar terkirim dengan status menunggu toko', (t) async {
    final (sesi, api) = await _pasang(t);
    await t.tap(_ubin(MenuPusat.barangMasuk));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Toko tujuan'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('faktur-0')), 'SJ-100');
    await t.enterText(find.byKey(const ValueKey('cari-barang-masuk')), 'gula');
    await t.testTextInput.receiveAction(TextInputAction.done);
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.tap(find.byKey(const ValueKey('hasil-b1')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Stok sekarang 38 pak'), findsOneWidget, reason: 'stok dan HPP toko tujuan tampil');
    expect(find.textContaining('HPP Rp'), findsWidgets);

    // Kosong: tidak terkirim.
    await t.ensureVisible(find.byKey(const ValueKey('kirim-ke-toko')));
    await t.tap(find.byKey(const ValueKey('kirim-ke-toko')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Jumlah masuk harus lebih dari 0'), findsWidgets);
    expect(api.barangMasukDikirim, isEmpty);

    await t.enterText(find.byKey(const ValueKey('jumlah-b1')), '12');
    await t.enterText(find.byKey(const ValueKey('hpp-b1')), '20000');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Harga jual harus lebih besar dari HPP'), findsWidgets, reason: 'HPP 20.000 ≥ harga jual 17.500');
    await t.tap(find.byKey(const ValueKey('kirim-ke-toko')));
    await t.pump(const Duration(milliseconds: 300));
    expect(api.barangMasukDikirim, isEmpty);

    await t.enterText(find.byKey(const ValueKey('hpp-b1')), '16800');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('stok jadi 50 pak, HPP jadi Rp 16.344'), findsOneWidget, reason: '(38×16.200 + 12×16.800) / 50');
    await _foto(t, '53-barang-masuk-pusat');
    await t.tap(find.byKey(const ValueKey('kirim-ke-toko')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Kirim ke toko').last);
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    final k = api.barangMasukDikirim.single;
    expect((k.cabangId, k.supplier, k.faktur), ('c1', 'Toko Utama', 'SJ-100'));
    expect((k.item.single.barangId, k.item.single.jumlah, k.item.single.hpp, k.item.single.hargaJual), ('b1', 12, 16800, 17500));
    expect(k.item.single.grosir.single.minQty, 10, reason: 'grosir yang berlaku ikut terkirim');
    expect(find.text('Menunggu toko'), findsOneWidget);
    await sesi.keluar();
  });

  testWidgets('Barang & harga: pilih toko mana yang menjual barang; menyalakan toko yang belum menjual', (t) async {
    final (sesi, api) = await _pasang(t);
    await t.tap(_ubin(MenuPusat.barang));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.tap(find.byKey(const ValueKey('toko-barang-b1')));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Dijual di toko mana: Gula Pasir 1 kg'), findsOneWidget);
    expect(t.widget<SwitchListTile>(find.byKey(const ValueKey('dijual-c1'))).value, isTrue);
    expect(t.widget<SwitchListTile>(find.byKey(const ValueKey('dijual-c2'))).value, isFalse);
    expect(find.text('Tidak dijual'), findsOneWidget, reason: 'c2 pernah ada tapi tidak dijual');
    await _foto(t, '54-toko-barang');
    await t.tap(find.byKey(const ValueKey('dijual-c2')));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(api.aturToko.single, (cabangId: 'c2', barangId: 'b1', dijual: true));
    expect(t.widget<SwitchListTile>(find.byKey(const ValueKey('dijual-c2'))).value, isTrue);
    await t.tap(find.byKey(const ValueKey('dijual-c1')));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(api.aturToko.last, (cabangId: 'c1', barangId: 'b1', dijual: false));
    await sesi.keluar();
  });

  testWidgets('sesi habis di server → kembali ke layar masuk dengan pesan', (t) async {
    final (sesi, api) = await _pasang(t);
    api.sesiHabis = true;
    await t.tap(_ubin(MenuPusat.transaksi));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(sesi.admin, isNull);
    expect(find.text('Sesi berakhir, silakan masuk lagi'), findsOneWidget);
  });

  testWidgets('keluar otomatis setelah 10 menit tidak dipakai', (t) async {
    final (sesi, _) = await _pasang(t);
    await t.pump(const Duration(minutes: 9));
    expect(sesi.admin, isNotNull);
    await t.tap(_ubin(MenuPusat.log)); // ada aktivitas: hitungan diulang
    await t.pump(const Duration(minutes: 9));
    expect(sesi.admin, isNotNull);
    await t.pump(const Duration(minutes: 2));
    expect(sesi.admin, isNull);
    expect(find.textContaining('10 menit'), findsWidgets);
  });
}
