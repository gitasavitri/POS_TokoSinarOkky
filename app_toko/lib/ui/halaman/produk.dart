import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pos_core/pos_core.dart';

import '../../data/model.dart';
import '../../layanan/aplikasi.dart';
import '../komponen/umum.dart';
import '../tema.dart';
import 'cetak_label.dart';

/// Daftar barang toko ini: harga, HPP, stok, stok minimum, stok opname.
class IsiProduk extends StatefulWidget {
  const IsiProduk({super.key});
  @override
  State<IsiProduk> createState() => _IsiProdukState();
}

class _IsiProdukState extends State<IsiProduk> {
  final _kata = TextEditingController();
  List<DetailBarang> _daftar = [];
  bool _hanyaMenipis = false;
  bool _nonaktif = false;
  NilaiStok? _nilai;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  void _muat() {
    final app = context.app;
    _nilai = app.boleh(Izin.lihatHpp) ? app.katalog.nilaiStok(app.cabang.id) : null;
    setState(() => _daftar = _nonaktif
        ? app.katalog.daftarNonaktif(app.cabang.id, kata: _kata.text)
        : (_hanyaMenipis ? app.katalog.stokMenipis(app.cabang.id) : app.katalog.daftarToko(app.cabang.id, kata: _kata.text)));
  }

  Future<void> _opname(DetailBarang b) async {
    final fisik = TextEditingController();
    final alasan = TextEditingController(text: 'Stok opname');
    final minimum = TextEditingController(text: '${b.stokMinimum}');
    final ok = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(b.nama, style: const TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 480,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Stok di sistem: ${b.stok} ${b.satuan}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            TextField(
              controller: fisik,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              decoration: InputDecoration(labelText: 'Stok hasil hitung fisik (${b.satuan})', hintText: 'kosongkan kalau hanya mengubah stok minimum'),
            ),
            const SizedBox(height: 14),
            TextField(controller: alasan, style: const TextStyle(fontSize: 18), decoration: const InputDecoration(labelText: 'Catatan')),
            const SizedBox(height: 14),
            TextField(
              controller: minimum,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: const TextStyle(fontSize: 19),
              decoration: const InputDecoration(labelText: 'Stok minimum (peringatan stok hampir habis)'),
            ),
          ]),
        ),
        actions: [
          if (context.app.boleh(Izin.nonaktifkanBarang))
            TextButton(
              onPressed: () => Navigator.pop(d, 'nonaktif'),
              style: TextButton.styleFrom(foregroundColor: Warna.merah),
              child: const Text('Nonaktifkan barang'),
            ),
          OutlinedButton(onPressed: () => Navigator.pop(d), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(d, 'ok'), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok == null || !mounted) return;
    if (ok == 'nonaktif') return _aturAktif(b, aktif: false);
    final app = context.app;
    try {
      final p = app.penggunaAktif!;
      final m = bacaAngka(minimum.text);
      if (m != b.stokMinimum) app.katalog.aturStokMinimum(b.id, app.cabang.id, m, olehId: p.id);
      if (fisik.text.isNotEmpty) {
        final s = app.barangMasuk.stokOpname(cabangId: app.cabang.id, barangId: b.id, stokFisik: bacaAngka(fisik.text), alasan: alasan.text, oleh: p);
        tampilkanPesan(context, s == 0 ? 'Stok cocok, tidak ada selisih.' : 'Selisih ${s > 0 ? '+' : ''}$s ${b.satuan} tercatat.');
      } else {
        tampilkanPesan(context, 'Tersimpan.');
      }
      _muat();
    } catch (e) {
      tampilkanPesan(context, pesanGalat(e), galat: true);
    }
  }

  /// Menonaktifkan / mengaktifkan lagi barang. Tidak menghapus apa pun: stok, harga, dan riwayat tetap.
  Future<void> _aturAktif(DetailBarang b, {required bool aktif}) async {
    final yakin = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(aktif ? 'Aktifkan lagi barang ini?' : 'Nonaktifkan barang ini?', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(
          aktif
              ? '${b.nama} akan muncul lagi di kasir dan pencarian.'
              : '${b.nama} tidak akan muncul di kasir dan pencarian.\n'
                  '${b.stok > 0 ? 'Stoknya masih ${b.stok} ${b.satuan} dan tetap tercatat. ' : ''}'
                  'Riwayat penjualan dan stok tidak dihapus. Bisa diaktifkan lagi kapan saja.',
          style: const TextStyle(fontSize: 17),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(d, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(aktif ? 'Aktifkan' : 'Nonaktifkan')),
        ],
      ),
    );
    if (yakin != true || !mounted) return;
    final app = context.app;
    try {
      app.katalog.aturAktif(b.id, app.cabang.id, aktif: aktif, oleh: app.penggunaAktif!);
      tampilkanPesan(context, aktif ? '${b.nama} diaktifkan lagi.' : '${b.nama} dinonaktifkan.');
      _muat();
    } catch (e) {
      tampilkanPesan(context, pesanGalat(e), galat: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bolehOpname = context.app.boleh(Izin.stokOpname);
    final bolehNonaktif = context.app.boleh(Izin.nonaktifkanBarang);
    final bolehLabel = context.app.boleh(Izin.cetakLabelHarga);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _kata,
              style: const TextStyle(fontSize: 19),
              decoration: const InputDecoration(hintText: 'Cari nama atau barcode', prefixIcon: Icon(Icons.search)),
              onChanged: (_) => _muat(),
            ),
          ),
          const SizedBox(width: 14),
          FilterChip(
            label: const Text('Hanya stok hampir habis', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            selected: _hanyaMenipis,
            padding: const EdgeInsets.all(10),
            onSelected: (v) {
              _hanyaMenipis = v;
              if (v) _nonaktif = false;
              _muat();
            },
          ),
          if (bolehNonaktif) ...[
            const SizedBox(width: 10),
            FilterChip(
              key: const ValueKey('filter-nonaktif'),
              label: const Text('Barang nonaktif', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              selected: _nonaktif,
              padding: const EdgeInsets.all(10),
              onSelected: (v) {
                _nonaktif = v;
                if (v) _hanyaMenipis = false;
                _muat();
              },
            ),
          ],
          if (bolehLabel) ...[
            const SizedBox(width: 10),
            OutlinedButton.icon(
              key: const ValueKey('tombol-cetak-label'),
              onPressed: () => bukaCetakLabel(context),
              icon: const Icon(Icons.sell_outlined),
              label: const Text('Cetak label'),
            ),
          ],
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Text(_nonaktif ? '${_daftar.length} barang nonaktif · Klik barang untuk mengaktifkannya lagi.' : '${_daftar.length} barang · Barang baru ditambahkan lewat Barang masuk.', style: const TextStyle(fontSize: 15.5, color: Warna.teksPudar)),
      ),
      if (_nilai != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
          child: Container(
            key: const ValueKey('nilai-stok'),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: Warna.garis, width: 2)),
            child: Row(children: [
              const Icon(Icons.account_balance_wallet_outlined, color: Warna.utamaGelap),
              const SizedBox(width: 12),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Nilai stok (modal)', style: TextStyle(fontSize: 15.5, color: Warna.teksPudar)),
                Text(formatRupiah(_nilai!.nilai),
                    key: const ValueKey('nilai-stok-angka'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Warna.utamaGelap)),
              ]),
              const SizedBox(width: 24),
              Expanded(
                child: Text(
                  '${formatAngka(_nilai!.jenisBerstok)} jenis barang berstok · stok × HPP rata-rata'
                  '${_nilai!.tanpaHpp > 0 ? '\n${_nilai!.tanpaHpp} barang belum punya HPP, tidak ikut dihitung' : ''}',
                  style: const TextStyle(fontSize: 15.5, color: Warna.teksPudar),
                ),
              ),
            ]),
          ),
        ),
      const SizedBox(height: 10),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(24, 0, 24, 24), children: [
          Panel(
            padding: EdgeInsets.zero,
            child: TabelSederhana(
              kolom: const ['Barang', 'Kategori', 'Harga', 'Grosir', 'HPP', 'Stok'],
              lebar: const [6, 3, 3, 4, 3, 3],
              rataKanan: const {2, 4, 5},
              onTap: _nonaktif ? (i) => _aturAktif(_daftar[i], aktif: true) : (bolehOpname ? (i) => _opname(_daftar[i]) : null),
              baris: [
                for (final b in _daftar)
                  [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(b.nama, style: gayaSelTebal),
                      Text(b.barcode ?? 'tanpa barcode', style: const TextStyle(fontSize: 14, color: Warna.teksPudar)),
                    ]),
                    Text(b.kategoriNama, style: gayaSel),
                    Text(b.harga == null ? '-' : formatRupiah(b.harga!.eceran), style: gayaSelTebal),
                    Text(b.harga == null || b.harga!.grosir.isEmpty ? '-' : b.harga!.grosir.map((t) => '≥${t.minQty}: ${formatAngka(t.harga)}').join('\n'),
                        style: const TextStyle(fontSize: 15)),
                    Text(b.hpp == null ? '-' : formatRupiah(b.hpp!), style: gayaSel),
                    Text('${b.stok} ${b.satuan}',
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: b.stok <= 0 ? Warna.merah : (b.stokMinimum > 0 && b.stok <= b.stokMinimum ? Warna.oranye : Warna.teks))),
                  ],
              ],
            ),
          ),
          if (bolehOpname)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text('Klik barang untuk stok opname, mengatur stok minimum, atau menonaktifkannya.', style: TextStyle(fontSize: 15.5, color: Warna.teksPudar)),
            ),
        ]),
      ),
    ]);
  }
}
