// Sinkronisasi di sisi toko.
//
// Bagian 1 (selalu jalan): antrean outbox dan penerapan data dari pusat, tanpa server.
// Bagian 2 (uji ujung-ke-ujung): hanya jalan kalau variabel lingkungan berikut diisi:
//   POS_SERVER_UJI  alamat Server Pusat uji, mis. http://127.0.0.1:3999
//   POS_KODE_UJI    dua kode pendaftaran dipisah koma (dari `npm run buat-kode`)
// Server uji sebaiknya dijalankan dengan SINKRON_JEDA_DETIK=0.

import 'dart:convert';
import 'dart:io';

import 'package:app_toko/data/database.dart';
import 'package:app_toko/data/model.dart';
import 'package:app_toko/data/repo/barang_masuk_repo.dart';
import 'package:app_toko/data/repo/katalog_repo.dart';
import 'package:app_toko/data/repo/pengaturan_repo.dart';
import 'package:app_toko/data/repo/pengguna_repo.dart';
import 'package:app_toko/data/repo/penjualan_repo.dart';
import 'package:app_toko/data/repo/setup_repo.dart';
import 'package:app_toko/data/repo/harga_repo.dart';
import 'package:app_toko/data/repo/sinkron_repo.dart';
import 'package:app_toko/layanan/sinkron.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_core/pos_core.dart';

class Toko {
  Toko._(this.db, this.cabang, this.admin, this.kasir);
  final DatabaseToko db;
  final InfoCabang cabang;
  final Pengguna admin;
  final Pengguna kasir;

  KatalogRepo get katalog => KatalogRepo(db);
  SinkronRepo get sinkron => SinkronRepo(db);

  static Future<Toko> baru(String kode, {DateTime Function()? jam}) async {
    final db = DatabaseToko.memori(jam: jam);
    await SetupRepo(db).siapkan(
      namaToko: 'TOKO CONTOH',
      kodeCabang: kode,
      namaCabang: 'Contoh $kode',
      alamat: 'Jl. Contoh',
      pesanStruk: 'Terima kasih',
      namaAdmin: 'Admin $kode',
      namaPenggunaAdmin: 'admin.${kode.toLowerCase()}',
      sandiAdmin: 'sandi-panjang-1',
      rahasiaTotp: base32Encode(ascii.encode('12345678901234567890')),
      pinAdmin: '908172',
    );
    final cabang = PengaturanRepo(db).infoCabang()!;
    final pengguna = PenggunaRepo(db);
    final admin = pengguna.semua(cabang.id).firstWhere((p) => p.peran == Peran.admin);
    final kasir = pengguna.ambil(await pengguna.tambah(cabangId: cabang.id, nama: 'Kasir $kode', peran: Peran.kasir, pin: '482913', olehId: admin.id))!;
    return Toko._(db, cabang, admin, kasir);
  }

  /// Barang baru lewat barang masuk + satu penjualan.
  String barangMasukDanJual({String barcode = '8990001', int qty = 12}) {
    final kat = katalog.kategori().firstWhere((k) => k.nama == 'Sembako');
    BarangMasukRepo(db).kirim(
      cabang: cabang,
      oleh: admin,
      draft: DraftBarangMasuk(supplierId: idSupplierTokoUtama, noFaktur: 'F-001', item: [
        DraftItemMasuk(
          barcode: barcode,
          nama: 'Gula Pasir 1 kg',
          kategoriId: kat.id,
          satuan: 'pak',
          jumlah: 50,
          hpp: 16200,
          hargaJual: 17500,
          grosir: const [TingkatGrosir(minQty: 10, harga: 17000)],
        ),
      ]),
    );
    final jual = PenjualanRepo(db);
    final shift = jual.bukaShift(cabangId: cabang.id, kasirId: kasir.id, modalAwal: 100000);
    jual.simpan(
      cabang: cabang,
      kasir: kasir,
      shift: shift,
      keranjang: Keranjang()..tambah(katalog.untukKasirBarcode(barcode, cabang.id)!, qty: qty),
      metode: MetodeBayar.tunai,
      uangDiterima: 300000,
    );
    return katalog.cariBarcode(barcode, cabang.id)!.id;
  }
}

Map<String, Object?> ubahan(String tabel, Map<String, Object?> baris) => {'seq': 1, 'tabel': tabel, 'baris': baris};

void main() {
  group('antrean kirim', () {
    test('urut sesuai waktu dibuat; rahasia TOTP tidak ikut terkirim', () async {
      final t = await Toko.baru('A01');
      final a = t.sinkron.antrean(batas: 1000);
      expect(a.first.tabel, 'cabang');
      expect(a.where((i) => i.tabel == 'kategori').map((i) => i.barisId), containsAll(kategoriAwal.values));
      final admin = a.firstWhere((i) => i.tabel == 'pengguna' && i.barisId == t.admin.id);
      final isi = jsonDecode(admin.payload) as Map<String, Object?>;
      expect(isi.containsKey('totp_secret'), isFalse);
      expect(isi['sandi_hash'], startsWith(r'$argon2id$'));
      final masih = t.db.satu('SELECT totp_secret FROM pengguna WHERE id = ?', [t.admin.id])!;
      expect(masih['totp_secret'], isNotNull, reason: 'di PC toko tetap tersimpan');
    });

    test('yang diterima ditandai terkirim; yang ditolak dicoba lagi nanti', () async {
      final t = await Toko.baru('A01');
      final semua = t.sinkron.antrean(batas: 1000);
      t.sinkron.tandaiHasil(diterima: [for (final i in semua.skip(1)) i.id], ditolak: [semua.first.id]);
      expect(t.sinkron.jumlahAntrean(), 1);
      expect(t.sinkron.antrean().single.id, semua.first.id);
    });
  });

  group('ganti alamat server', () {
    test('alamat baru dicek dulu; token tetap, tidak perlu daftar ulang', () async {
      final t = await Toko.baru('A01');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) {
        r.response.headers.contentType = ContentType.json;
        r.response.write(r.uri.path == '/api/sehat' ? '{"ok":true}' : '{"galat":"x"}');
        r.response.close();
      });
      final pengaturan = PengaturanRepo(t.db)
        ..simpan(PengaturanRepo.kServerUrl, 'http://localhost:1')
        ..simpan(PengaturanRepo.kTokenPerangkat, 'token-lama');
      final s = LayananSinkron(t.db);
      await expectLater(s.gantiAlamat(alamat: 'http://pos.contoh.com', olehId: t.admin.id), throwsA(isA<GalatSinkron>()),
          reason: 'http di luar jaringan lokal ditolak');
      await expectLater(s.gantiAlamat(alamat: 'http://127.0.0.1:1', olehId: t.admin.id), throwsA(isA<GalatSinkron>()),
          reason: 'alamat yang tidak menjawab ditolak');
      expect(s.alamatServer, 'http://localhost:1');

      await s.gantiAlamat(alamat: 'http://127.0.0.1:${server.port}/', olehId: t.admin.id);
      expect(s.alamatServer, 'http://127.0.0.1:${server.port}');
      expect(pengaturan.ambil(PengaturanRepo.kTokenPerangkat), 'token-lama');
      expect(t.db.satu("SELECT COUNT(*) AS n FROM log_aktivitas WHERE aksi = 'ganti_alamat_server'")!['n'], 1);
      await s.sinkronSekarang(); // tunggu sinkron yang langsung dimulai setelah ganti alamat
      s.dispose();
      await server.close(force: true);
    });
  });

  group('terapkan data dari pusat', () {
    late Toko t;
    const adminPusat = 'a0000000-0000-4000-8000-000000000001';
    final penggunaPusat = {
      'id': adminPusat, 'cabang_id': null, 'nama': 'Admin Pusat', 'nama_pengguna': 'admin.a01', 'peran': 'admin',
      'pin_hash': null, 'sandi_hash': '!', 'gagal_login': 0, 'terkunci': 0, 'aktif': 1,
      'created_at': '2026-11-01T00:00:00Z', 'updated_at': '2026-11-01T00:00:00Z',
    };

    setUp(() async => t = await Toko.baru('A01'));

    test('harga pusat yang lebih baru menggantikan harga toko; grosir ikut; tidak masuk outbox', () {
      final id = t.barangMasukDanJual();
      expect(t.katalog.hargaBerlaku(id, t.cabang.id)!.$2.eceran, 17500);
      final outboxSebelum = t.sinkron.jumlahAntrean();
      final hargaId = buatId();
      final h = t.sinkron.terapkan([
        ubahan('pengguna', penggunaPusat),
        ubahan('harga_jual', {
          'id': hargaId, 'barang_id': id, 'cabang_id': null, 'harga': 18000, 'sumber': 'pusat', 'ref_id': null, 'alasan': 'naik',
          'dibuat_oleh': adminPusat, 'disetujui_oleh': null, 'berlaku_mulai': '2030-01-01T00:00:00Z', 'created_at': '2030-01-01T00:00:00Z',
        }),
        ubahan('harga_grosir', {'id': buatId(), 'harga_jual_id': hargaId, 'min_qty': 10, 'harga': 17500, 'created_at': '2030-01-01T00:00:00Z'}),
      ], kursorBaru: 42, cabangId: t.cabang.id);
      expect(h.masalah, isEmpty);
      expect(h.diterapkan, 3);
      expect(t.sinkron.kursor, 42);
      expect(t.sinkron.jumlahAntrean(), outboxSebelum, reason: 'data dari pusat tidak dikirim balik');
      // Harga pusat dijadwalkan mulai 2030 (lebih baru dari harga toko), jadi sekarang masih harga toko.
      expect(t.katalog.hargaBerlaku(id, t.cabang.id)!.$2.eceran, 17500);
      final dijadwalkan = t.db.satu('SELECT harga FROM harga_jual WHERE id = ?', [hargaId])!;
      expect(dijadwalkan['harga'], 18000);
      expect(t.db.satu('SELECT COUNT(*) AS n FROM harga_grosir WHERE harga_jual_id = ?', [hargaId])!['n'], 1);

    });

    test('harga pusat yang sudah berlaku menggantikan harga khusus toko yang lebih lama', () async {
      final lama = await Toko.baru('A01', jam: () => DateTime.utc(2026, 11, 1));
      final id = lama.barangMasukDanJual();
      final hargaId = buatId();
      lama.sinkron.terapkan([
        ubahan('pengguna', penggunaPusat),
        ubahan('harga_jual', {
          'id': hargaId, 'barang_id': id, 'cabang_id': null, 'harga': 18000, 'sumber': 'pusat', 'ref_id': null, 'alasan': 'naik',
          'dibuat_oleh': adminPusat, 'disetujui_oleh': null, 'berlaku_mulai': '2026-11-03T00:00:00Z', 'created_at': '2026-11-03T00:00:00Z',
        }),
        ubahan('harga_grosir', {'id': buatId(), 'harga_jual_id': hargaId, 'min_qty': 10, 'harga': 17500, 'created_at': '2026-11-03T00:00:00Z'}),
      ], kursorBaru: 1, cabangId: lama.cabang.id);
      final (_, h) = lama.katalog.hargaBerlaku(id, lama.cabang.id)!;
      expect(h.eceran, 18000);
      expect(h.grosir.single.harga, 17500);
      expect(hitungHargaBaris(h, 12).hargaSatuan, 17500, reason: 'harga grosir pusat dipakai di kasir');
    });

    test('usulan harga kasir diputuskan Admin pusat: harga baru berlaku, usulan ikut diputuskan, tidak masuk outbox', () async {
      var sekarang = DateTime.utc(2026, 11, 21, 8);
      final tk = await Toko.baru('A01', jam: () => sekarang);
      final id = tk.barangMasukDanJual();
      final repo = HargaRepo(tk.db);
      final usulanId = repo.ubahHarga(
          cabang: tk.cabang, barangId: id, hargaBaru: 17000, grosir: const [TingkatGrosir(minQty: 10, harga: 16500)], alasan: 'Promo', oleh: tk.kasir)!;
      expect(tk.katalog.hargaBerlaku(id, tk.cabang.id)!.$2.eceran, 17500, reason: 'harga lama tetap berlaku selama usulan menunggu');
      final outboxSebelum = tk.sinkron.jumlahAntrean();

      sekarang = DateTime.utc(2026, 11, 21, 10);
      final hargaId = buatId();
      final h = tk.sinkron.terapkan([
        ubahan('pengguna', penggunaPusat),
        ubahan('harga_jual', {
          'id': hargaId, 'barang_id': id, 'cabang_id': tk.cabang.id, 'harga': 17000, 'sumber': 'ubah_harga', 'ref_id': null, 'alasan': 'Promo',
          'dibuat_oleh': tk.kasir.id, 'disetujui_oleh': adminPusat, 'berlaku_mulai': '2026-11-21T09:00:00Z', 'created_at': '2026-11-21T09:00:00Z',
        }),
        ubahan('harga_grosir', {'id': buatId(), 'harga_jual_id': hargaId, 'min_qty': 10, 'harga': 16500, 'created_at': '2026-11-21T09:00:00Z'}),
        ubahan('usulan_harga', {
          ...tk.db.satu('SELECT * FROM usulan_harga WHERE id = ?', [usulanId])!,
          'status': 'disetujui', 'diputuskan_oleh': adminPusat, 'diputuskan_di': 'pusat', 'diputuskan_pada': '2026-11-21T09:00:00Z', 'harga_jual_id': hargaId,
        }),
      ], kursorBaru: 5, cabangId: tk.cabang.id);
      expect(h.masalah, isEmpty);
      expect(h.diterapkan, 4);
      expect(tk.katalog.hargaBerlaku(id, tk.cabang.id)!.$2.eceran, 17000);
      final u = repo.daftarUsulan(tk.cabang.id).single;
      expect(u.status, 'disetujui');
      expect(u.diputuskanOleh, 'Admin pusat');
      expect(repo.jumlahUsulanMenunggu(tk.cabang.id), 0);
      expect(repo.antreanLabel().single.hargaBaru, 17000, reason: 'label rak perlu dicetak ulang');
      expect(tk.sinkron.jumlahAntrean(), outboxSebelum, reason: 'keputusan pusat tidak dikirim balik');
    });

    test('HPP dari pusat: riwayat HPP bertambah di PC toko, tidak masuk outbox; HPP toko lain diabaikan', () async {
      final tk = await Toko.baru('A01');
      final id = tk.barangMasukDanJual();
      final hppAwal = tk.katalog.detail(id, tk.cabang.id)!.hpp!;
      final outboxSebelum = tk.sinkron.jumlahAntrean();
      final hppId = buatId();
      final h = tk.sinkron.terapkan([
        ubahan('hpp_barang', {'id': hppId, 'cabang_id': tk.cabang.id, 'barang_id': id, 'hpp': hppAwal + 700, 'ref_id': null, 'created_at': '2999-01-01T00:00:00Z'}),
        ubahan('hpp_barang', {'id': buatId(), 'cabang_id': buatId(), 'barang_id': id, 'hpp': 1, 'ref_id': null, 'created_at': '2999-01-01T00:00:00Z'}),
      ], kursorBaru: 2, cabangId: tk.cabang.id);
      expect(h.diterapkan, 1, reason: 'HPP toko lain tidak diterapkan');
      expect(tk.katalog.detail(id, tk.cabang.id)!.hpp, hppAwal + 700);
      expect(tk.sinkron.jumlahAntrean(), outboxSebelum, reason: 'HPP dari pusat tidak dikirim balik');
      final ulang = tk.sinkron.terapkan([
        ubahan('hpp_barang', {'id': hppId, 'cabang_id': tk.cabang.id, 'barang_id': id, 'hpp': hppAwal + 700, 'ref_id': null, 'created_at': '2999-01-01T00:00:00Z'}),
      ], kursorBaru: 3, cabangId: tk.cabang.id);
      expect(ulang.diterapkan, 0, reason: 'kiriman ulang dengan id sama diabaikan');
    });

    Map<String, Object?> perintah(Toko tk, String barangId, {int jumlah = 12, int hpp = 17000, int harga = 18000, String faktur = 'SJ-PUSAT-1', String? id}) => {
          'id': id ?? buatId(),
          'cabang_id': tk.cabang.id,
          'supplier_nama': 'Toko Utama',
          'no_faktur': faktur,
          'item_json': jsonEncode([
            {'barang_id': barangId, 'jumlah': jumlah, 'hpp': hpp, 'harga_jual': harga, 'grosir': [{'min_qty': 10, 'harga': 17500}]},
          ]),
          'dibuat_oleh': tk.admin.id,
          'status': 'menunggu',
          'pesan': null,
          'barang_masuk_id': null,
          'created_at': '2026-12-22T03:00:00Z',
          'diterapkan_pada': null,
        };

    test('barang masuk dari pusat: stok bertambah, HPP rata-rata memakai stok toko ini, harga berlaku, status dikirim balik', () async {
      var sekarang = DateTime.utc(2026, 12, 22, 3);
      final tk = await Toko.baru('A01', jam: () => sekarang);
      final id = tk.barangMasukDanJual(); // stok 50 - 12 = 38, HPP 16.200
      expect(tk.katalog.stok(id, tk.cabang.id), 38);
      sekarang = sekarang.add(const Duration(hours: 1));
      final p = perintah(tk, id);
      final h = tk.sinkron.terapkan([ubahan('perintah_barang_masuk', p)], kursorBaru: 5, cabangId: tk.cabang.id);
      expect(h.diterapkan, 1);
      expect(h.masalah, isEmpty);
      expect(tk.katalog.stok(id, tk.cabang.id), 50);
      expect(tk.katalog.detail(id, tk.cabang.id)!.hpp, ((38 * 16200 + 12 * 17000) / 50).round(), reason: 'rata-rata tertimbang dari stok toko ini');
      expect(tk.katalog.detail(id, tk.cabang.id)!.harga!.eceran, 18000, reason: 'Admin pusat: harga langsung berlaku');
      final r = tk.db.satu('SELECT * FROM perintah_barang_masuk WHERE id = ?', [p['id']])!;
      expect(r['status'], 'diterapkan');
      expect(r['barang_masuk_id'], isNotNull);
      final bm = tk.db.satu('SELECT * FROM barang_masuk WHERE id = ?', [r['barang_masuk_id']])!;
      expect(bm['status'], 'terkirim');
      expect(bm['no_faktur'], 'SJ-PUSAT-1');
      expect(bm['dibuat_oleh'], tk.admin.id);
      final kirim = tk.sinkron.antrean(batas: 500);
      expect(kirim.any((x) => x.tabel == 'perintah_barang_masuk' && jsonDecode(x.payload)['status'] == 'diterapkan'), isTrue, reason: 'status dikirim balik ke pusat');
      expect(kirim.any((x) => x.tabel == 'mutasi_stok'), isTrue, reason: 'stok masuk ikut dikirim ke pusat');

      final ulang = tk.sinkron.terapkan([ubahan('perintah_barang_masuk', p)], kursorBaru: 6, cabangId: tk.cabang.id);
      expect(ulang.diterapkan, 0, reason: 'perintah yang sama tidak diterapkan dua kali');
      expect(tk.katalog.stok(id, tk.cabang.id), 50);
      expect(() => tk.db.jalankan("UPDATE perintah_barang_masuk SET status = 'gagal' WHERE id = ?", [p['id']]), throwsA(anything), reason: 'sudah diterapkan, tidak bisa diubah');
      expect(() => tk.db.jalankan('DELETE FROM perintah_barang_masuk WHERE id = ?', [p['id']]), throwsA(anything));
    });

    test('barang masuk dari pusat yang gagal: tidak ada perubahan stok, status gagal + alasan; perintah toko lain diabaikan', () async {
      final tk = await Toko.baru('A01');
      final id = tk.barangMasukDanJual();
      final stokAwal = tk.katalog.stok(id, tk.cabang.id);
      final salah = perintah(tk, buatId());
      final lain = perintah(tk, id)..['cabang_id'] = buatId();
      final h = tk.sinkron.terapkan([ubahan('perintah_barang_masuk', salah), ubahan('perintah_barang_masuk', lain)], kursorBaru: 7, cabangId: tk.cabang.id);
      expect(h.diterapkan, 1, reason: 'perintah untuk toko lain diabaikan');
      final r = tk.db.satu('SELECT * FROM perintah_barang_masuk WHERE id = ?', [salah['id']])!;
      expect(r['status'], 'gagal');
      expect(r['pesan'], contains('belum sampai'));
      expect(r['barang_masuk_id'], isNull);
      expect(tk.katalog.stok(id, tk.cabang.id), stokAwal);
      expect(tk.db.satu('SELECT 1 FROM barang_masuk WHERE no_faktur = ?', ['SJ-PUSAT-1']), isNull, reason: 'tidak ada barang masuk setengah jadi');
    });

    test('usulan HPP kasir disetujui Admin pusat: HPP baru berlaku, usulan ikut diputuskan, tidak masuk outbox', () async {
      final tk = await Toko.baru('A01');
      final id = tk.barangMasukDanJual();
      final repo = HargaRepo(tk.db);
      final hppAwal = tk.katalog.detail(id, tk.cabang.id)!.hpp!;
      final usulanId = repo.ubahHpp(cabang: tk.cabang, barangId: id, hppBaru: hppAwal + 500, oleh: tk.kasir)!;
      expect(tk.katalog.detail(id, tk.cabang.id)!.hpp, hppAwal, reason: 'HPP lama tetap berlaku selama usulan menunggu');
      final outboxSebelum = tk.sinkron.jumlahAntrean();
      final hppId = buatId();
      final h = tk.sinkron.terapkan([
        ubahan('pengguna', penggunaPusat),
        ubahan('hpp_barang', {'id': hppId, 'cabang_id': tk.cabang.id, 'barang_id': id, 'hpp': hppAwal + 500, 'ref_id': usulanId, 'created_at': '2999-01-01T00:00:00Z'}),
        ubahan('usulan_hpp', {
          ...tk.db.satu('SELECT * FROM usulan_hpp WHERE id = ?', [usulanId])!,
          'status': 'disetujui', 'diputuskan_oleh': adminPusat, 'diputuskan_di': 'pusat', 'diputuskan_pada': '2999-01-01T00:00:00Z', 'hpp_barang_id': hppId,
        }),
      ], kursorBaru: 3, cabangId: tk.cabang.id);
      expect(h.masalah, isEmpty);
      expect(h.diterapkan, 3);
      expect(tk.katalog.detail(id, tk.cabang.id)!.hpp, hppAwal + 500);
      final u = repo.daftarUsulanHpp(tk.cabang.id).single;
      expect(u.status, 'disetujui');
      expect(u.diputuskanOleh, 'Admin pusat');
      expect(repo.jumlahUsulanHppMenunggu(tk.cabang.id), 0);
      expect(tk.sinkron.jumlahAntrean(), outboxSebelum, reason: 'keputusan pusat tidak dikirim balik');
    });

    test('usulan HPP yang sudah diputuskan di toko tidak diubah oleh keputusan pusat yang datang belakangan', () async {
      final tk = await Toko.baru('A01');
      final id = tk.barangMasukDanJual();
      final repo = HargaRepo(tk.db);
      final usulanId = repo.ubahHpp(cabang: tk.cabang, barangId: id, hppBaru: 99999, oleh: tk.kasir)!;
      repo.putuskanUsulanHpp(usulanId: usulanId, setuju: false, oleh: tk.admin);
      final baris = tk.db.satu('SELECT * FROM usulan_hpp WHERE id = ?', [usulanId])!;
      final h = tk.sinkron.terapkan([
        ubahan('pengguna', penggunaPusat),
        ubahan('usulan_hpp', {...baris, 'status': 'disetujui', 'diputuskan_oleh': adminPusat, 'diputuskan_di': 'pusat'}),
        ubahan('usulan_hpp', {...baris, 'id': buatId(), 'cabang_id': buatId()}),
      ], kursorBaru: 3, cabangId: tk.cabang.id);
      expect(h.diterapkan, 1, reason: 'hanya akun pusat yang diterapkan');
      expect(repo.daftarUsulanHpp(tk.cabang.id).single.status, 'ditolak');
    });

    test('usulan yang sudah diputuskan di toko tidak diubah oleh keputusan pusat yang datang belakangan; usulan toko lain diabaikan', () async {
      final tk = await Toko.baru('A01');
      final id = tk.barangMasukDanJual();
      final repo = HargaRepo(tk.db);
      final usulanId = repo.ubahHarga(cabang: tk.cabang, barangId: id, hargaBaru: 16000, grosir: const [], alasan: 'Promo', oleh: tk.kasir)!;
      repo.putuskanUsulan(usulanId: usulanId, setuju: false, oleh: tk.admin);
      final baris = tk.db.satu('SELECT * FROM usulan_harga WHERE id = ?', [usulanId])!;
      final h = tk.sinkron.terapkan([
        ubahan('pengguna', penggunaPusat),
        ubahan('usulan_harga', {...baris, 'status': 'disetujui', 'diputuskan_oleh': adminPusat, 'diputuskan_di': 'pusat'}),
        ubahan('usulan_harga', {...baris, 'id': buatId(), 'cabang_id': buatId()}),
      ], kursorBaru: 3, cabangId: tk.cabang.id);
      expect(h.diterapkan, 1, reason: 'hanya akun pusat yang diterapkan');
      expect(repo.daftarUsulan(tk.cabang.id).single.status, 'ditolak');
      expect(tk.katalog.hargaBerlaku(id, tk.cabang.id)!.$2.eceran, 17500);
    });

    test('akun Admin pusat tidak bisa dipakai masuk di toko, dan nama penggunanya tidak bentrok', () async {
      t.sinkron.terapkan([ubahan('pengguna', penggunaPusat)], kursorBaru: 1, cabangId: t.cabang.id);
      final r = t.db.satu('SELECT nama_pengguna, sandi_hash FROM pengguna WHERE id = ?', [adminPusat])!;
      expect(r['nama_pengguna'], 'pusat:admin.a01', reason: 'admin toko juga bernama admin.a01');
      final h = await PenggunaRepo(t.db).masukAdmin('pusat:admin.a01', '!', '000000');
      expect(h.pengguna, isNull);
    });

    test('barang dari toko lain: kategori dicocokkan dengan nama; barcode bentrok dilewati', () {
      t.barangMasukDanJual(barcode: '8990001');
      final kategoriLain = buatId();
      final barangBaru = buatId();
      final h = t.sinkron.terapkan([
        ubahan('barang', {
          'id': barangBaru, 'barcode': '8990555', 'nama': 'Kecap Manis', 'kategori_id': kategoriLain, 'kategori_nama': 'Bumbu dapur',
          'satuan': 'botol', 'aktif': 1, 'created_at': '2026-11-05T00:00:00Z', 'updated_at': '2026-11-05T00:00:00Z',
        }),
        ubahan('barang', {
          'id': buatId(), 'barcode': '8990001', 'nama': 'Gula Kembar', 'kategori_id': kategoriAwal['Sembako'], 'kategori_nama': 'Sembako',
          'satuan': 'pak', 'aktif': 1, 'created_at': '2026-11-05T00:00:00Z', 'updated_at': '2026-11-05T00:00:00Z',
        }),
      ], kursorBaru: 5, cabangId: t.cabang.id);
      expect(h.diterapkan, 1);
      expect(h.masalah.single, contains('8990001'));
      final b = t.db.satu('SELECT kategori_id FROM barang WHERE id = ?', [barangBaru])!;
      expect(b['kategori_id'], kategoriAwal['Bumbu dapur']);
      expect(t.katalog.cariBarcode('8990001', t.cabang.id)!.nama, 'Gula Pasir 1 kg');
      expect(t.katalog.untukKasirBarcode('8990555', t.cabang.id), isNull, reason: 'barang katalog belum dijual di toko ini sampai ada barang masuk / diatur pusat');
    });

    test('data master lama dari pusat tidak menimpa versi toko yang lebih baru; data cabang lain diabaikan', () {
      final id = t.barangMasukDanJual();
      final sekarang = t.db.satu('SELECT * FROM barang WHERE id = ?', [id])!;
      final h = t.sinkron.terapkan([
        ubahan('barang', {...sekarang, 'nama': 'Nama lama', 'updated_at': '2020-01-01T00:00:00Z'}),
        ubahan('barang_cabang', {'cabang_id': buatId(), 'barang_id': id, 'aktif': 1, 'stok_minimum': 0, 'created_at': 'x', 'updated_at': 'x'}),
        ubahan('cabang', {'id': buatId(), 'kode': 'Z99', 'nama': 'Lain', 'alamat': '', 'pesan_struk': '', 'aktif': 1, 'created_at': 'x', 'updated_at': 'x'}),
      ], kursorBaru: 7, cabangId: t.cabang.id);
      expect(h.diterapkan, 0);
      expect(h.dilewati, 3);
      expect(t.db.satu('SELECT nama FROM barang WHERE id = ?', [id])!['nama'], 'Gula Pasir 1 kg');
    });

    test('baris yang gagal tidak membatalkan baris lain', () {
      final h = t.sinkron.terapkan([
        ubahan('harga_grosir', {'id': buatId(), 'harga_jual_id': buatId(), 'min_qty': 10, 'harga': 100, 'created_at': 'x'}),
        ubahan('kategori', {'id': buatId(), 'nama': 'Alat tulis', 'aktif': 1, 'created_at': '2026-11-05T00:00:00Z'}),
      ], kursorBaru: 9, cabangId: t.cabang.id);
      expect(h.diterapkan, 1);
      expect(h.masalah.single, startsWith('harga_grosir'));
      expect(t.katalog.kategori().map((k) => k.nama), contains('Alat tulis'));
    });
  });

  test('alamat server wajib https (kecuali localhost untuk uji)', () {
    expect(KlienPusat.periksaAlamat('https://pos.contoh.com/').toString(), 'https://pos.contoh.com');
    expect(KlienPusat.periksaAlamat('http://127.0.0.1:3000').port, 3000);
    expect(() => KlienPusat.periksaAlamat('http://pos.contoh.com'), throwsA(isA<GalatSinkron>()));
    expect(() => KlienPusat.periksaAlamat('bukan alamat'), throwsA(isA<GalatSinkron>()));
  });

  final server = Platform.environment['POS_SERVER_UJI'];
  final kode = (Platform.environment['POS_KODE_UJI'] ?? '').split(',');
  group('ujung ke ujung dengan Server Pusat', skip: server == null || kode.length < 2 ? 'POS_SERVER_UJI / POS_KODE_UJI tidak diisi' : false, () {
    test('toko A kirim semua data; toko B menerima barang A di katalognya', () async {
      // Kode cabang acak supaya test bisa diulang di server yang sama.
      final acak = (DateTime.now().millisecondsSinceEpoch % 46656).toRadixString(36).toUpperCase().padLeft(3, '0');
      final a = await Toko.baru('A$acak');
      final b = await Toko.baru('B$acak');
      final barcode = '8997${DateTime.now().microsecondsSinceEpoch}';
      final barangA = a.barangMasukDanJual(barcode: barcode);

      final sa = LayananSinkron(a.db);
      await sa.daftar(alamat: server!, kode: kode[0], namaPerangkat: 'PC uji A', olehId: a.admin.id);
      await sa.sinkronSekarang();
      expect(sa.galatTerakhir, isNull);
      expect(sa.ditolakTerakhir, isEmpty, reason: 'semua jenis data dari aplikasi diterima server');
      expect(a.sinkron.jumlahAntrean(), 0);

      final sb = LayananSinkron(b.db);
      await sb.daftar(alamat: server, kode: kode[1], namaPerangkat: 'PC uji B', olehId: b.admin.id);
      await sb.sinkronSekarang();
      expect(sb.galatTerakhir, isNull);
      expect(b.katalog.cariBarcode(barcode, b.cabang.id)?.id, barangA, reason: 'katalog barang bersama');
      expect(b.katalog.hargaBerlaku(barangA, b.cabang.id), isNull, reason: 'harga khusus toko A tidak ikut ke toko B');

      // Daftar ulang dengan kode yang sama ditolak.
      final c = await Toko.baru('C$acak');
      await expectLater(
        LayananSinkron(c.db).daftar(alamat: server, kode: kode[0], namaPerangkat: 'PC uji C', olehId: c.admin.id),
        throwsA(isA<GalatSinkron>().having((e) => e.status, 'status', 403)),
      );
      sa.dispose();
      sb.dispose();
    });
  });
}
