import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pos_core/pos_core.dart';
import 'package:pos_ui/pos_ui.dart';

import '../../data/model.dart';
import '../../layanan/sesi.dart';
import '../komponen.dart';
import 'barang.dart';

/// Barang masuk dari pusat: admin memilih toko dulu, lalu mengisi barang masuk seperti di layar kasir.
/// Yang dikirim hanya perintahnya; PC toko yang menerapkan (stok, HPP rata-rata dari stok toko itu, harga) saat sinkron.
class IsiBarangMasuk extends StatefulWidget {
  const IsiBarangMasuk({super.key});
  @override
  State<IsiBarangMasuk> createState() => _IsiBarangMasukState();
}

class _Baris {
  _Baris({required this.barang, required this.stok, required this.hppSekarang, int hargaJual = 0, List<TingkatGrosir> grosir = const []})
      : harga = TextEditingController(text: hargaJual > 0 ? formatAngka(hargaJual) : ''),
        tingkat = [for (final t in grosir) (TextEditingController(text: '${t.minQty}'), TextEditingController(text: formatAngka(t.harga)))];
  final BarangPusat barang;
  final int stok;
  final int? hppSekarang;
  final jumlah = TextEditingController();
  final hpp = TextEditingController();
  final TextEditingController harga;
  final List<(TextEditingController, TextEditingController)> tingkat;

  int get nJumlah => bacaAngka(jumlah.text);
  int get nHpp => bacaAngka(hpp.text);
  int get nHarga => bacaAngka(harga.text);
  List<TingkatGrosir> get nGrosir => [for (final (q, h) in tingkat) TingkatGrosir(minQty: bacaAngka(q.text), harga: bacaAngka(h.text))];

  String? get salah {
    if (nJumlah <= 0) return 'Jumlah masuk harus lebih dari 0.';
    if (hpp.text.trim().isEmpty) return 'Isi HPP masuk.';
    if (nHarga <= 0) return 'Harga jual wajib diisi.';
    if (nHpp >= nHarga) return 'Harga jual harus lebih besar dari HPP.';
    final g = periksaTingkatGrosir(eceran: nHarga, hpp: nHpp, tingkat: nGrosir);
    if (g.isNotEmpty) return 'Grosir tingkat ${g.keys.first + 1}: ${g.values.first}';
    return null;
  }
}

class _IsiBarangMasukState extends State<IsiBarangMasuk> {
  String? _cabangId;
  String? _supplier;
  final _faktur = TextEditingController();
  final _cari = TextEditingController();
  final _baris = <_Baris>[];
  List<BarangPusat> _hasilCari = const [];
  Map<String, StokBarang> _stokToko = {};
  String? _galat;
  bool _sibuk = false;
  int _versi = 0;

  Future<void> _muatStok(String cabangId) async {
    final daftar = await context.sesi.pakai((api) => api.stok(cabangId));
    if (!mounted || _cabangId != cabangId) return;
    setState(() => _stokToko = {for (final s in daftar) s.id: s});
  }

  Future<void> _cariBarang(String kata) async {
    if (kata.trim().isEmpty) return setState(() => _hasilCari = const []);
    try {
      final hasil = await context.sesi.pakai((api) => api.barang(kata: kata.trim()));
      if (mounted) setState(() => _hasilCari = hasil.take(8).toList());
    } on GalatServer catch (e) {
      if (mounted) setState(() => _galat = e.pesan);
    }
  }

  void _tambah(BarangPusat b) {
    if (_baris.any((x) => x.barang.id == b.id)) {
      setState(() => _galat = '"${b.nama}" sudah ada di daftar.');
      return;
    }
    final s = _stokToko[b.id];
    final harga = s?.hargaEceran ?? b.harga?.eceran ?? 0;
    final grosir = s?.grosir ?? b.harga?.grosir ?? const <TingkatGrosir>[];
    setState(() {
      _baris.add(_Baris(barang: b, stok: s?.stok ?? 0, hppSekarang: s?.hpp, hargaJual: harga, grosir: grosir));
      _hasilCari = const [];
      _cari.clear();
      _galat = null;
    });
  }

  Future<void> _kirim(List<CabangPusat> cabang) async {
    final toko = cabang.firstWhere((c) => c.id == _cabangId);
    if (_supplier == null) return setState(() => _galat = 'Pilih supplier.');
    if (_faktur.text.trim().isEmpty) return setState(() => _galat = 'Isi nomor faktur / surat jalan.');
    if (_baris.isEmpty) return setState(() => _galat = 'Belum ada barang.');
    for (final (i, b) in _baris.indexed) {
      final s = b.salah;
      if (s != null) return setState(() => _galat = 'Barang no. ${i + 1} (${b.barang.nama}): $s');
    }
    final ok = await konfirmasi(
      context,
      judul: 'Kirim barang masuk ke ${toko.kode}?',
      isi: '${_baris.length} jenis barang, faktur ${_faktur.text.trim()}. Stok dan HPP baru dihitung di PC toko begitu tersambung (±1 menit). '
          'Setelah diterapkan tidak bisa dibatalkan, hanya dikoreksi.',
      ya: 'Kirim ke toko',
    );
    if (!ok || !mounted) return;
    setState(() {
      _sibuk = true;
      _galat = null;
    });
    try {
      await context.sesi.pakai((api) => api.kirimBarangMasuk(
            cabangId: toko.id,
            supplierNama: _supplier!,
            noFaktur: _faktur.text.trim(),
            item: [
              for (final b in _baris)
                ItemMasukPusat(barangId: b.barang.id, nama: b.barang.nama, satuan: b.barang.satuan, jumlah: b.nJumlah, hpp: b.nHpp, hargaJual: b.nHarga, grosir: b.nGrosir),
            ],
          ));
      if (!mounted) return;
      setState(() {
        _baris.clear();
        _faktur.clear();
        _versi++;
      });
      tampilkanPesan(context, 'Terkirim ke ${toko.kode}. Status: menunggu toko.');
    } on GalatServer catch (e) {
      setState(() => _galat = e.pesan);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) => Muat<(List<CabangPusat>, List<SupplierPusat>)>(
        ambil: (s) => s.pakai((api) async => (await api.cabang(), await api.supplier())),
        isi: (context, data, _) {
          final (cabang, supplier) = data;
          if (cabang.isEmpty) {
            return const Padding(padding: EdgeInsets.all(24), child: KotakPesan('Belum ada toko yang terdaftar.', jenis: JenisPesan.info));
          }
          if (_cabangId == null) {
            _cabangId = cabang.first.id;
            WidgetsBinding.instance.addPostFrameCallback((_) => _muatStok(_cabangId!));
          }
          _supplier ??= supplier.where((s) => s.tokoUtama).firstOrNull?.nama ?? supplier.firstOrNull?.nama;
          final toko = cabang.firstWhere((c) => c.id == _cabangId);
          return ListView(padding: const EdgeInsets.all(24), children: [
            Panel(
              child: Wrap(spacing: 16, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Toko tujuan', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Warna.teksPudar)),
                  const SizedBox(height: 4),
                  PilihCabang(
                    key: const ValueKey('toko-tujuan'),
                    cabang: cabang,
                    nilai: _cabangId,
                    bolehSemua: false,
                    onUbah: (v) {
                      if (v == null || v == _cabangId) return;
                      setState(() {
                        _cabangId = v;
                        _baris.clear();
                        _stokToko = {};
                        _galat = null;
                      });
                      _muatStok(v);
                    },
                  ),
                ]),
                SizedBox(
                  width: 280,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('supplier-$_supplier'),
                    initialValue: _supplier,
                    decoration: const InputDecoration(labelText: 'Supplier'),
                    items: [for (final s in supplier) DropdownMenuItem(value: s.nama, child: Text(s.nama))],
                    onChanged: (v) => setState(() => _supplier = v),
                  ),
                ),
                SizedBox(
                  width: 280,
                  child: TextField(key: ValueKey('faktur-$_versi'), controller: _faktur, style: const TextStyle(fontSize: 18), decoration: const InputDecoration(labelText: 'No. faktur / surat jalan')),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('cari-barang-masuk'),
                      controller: _cari,
                      style: const TextStyle(fontSize: 19),
                      decoration: const InputDecoration(hintText: 'Cari barang (nama atau barcode), lalu Enter', prefixIcon: Icon(Icons.search)),
                      onSubmitted: _cariBarang,
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    key: const ValueKey('barang-baru-masuk'),
                    onPressed: () async {
                      if (await dialogBarang(context, null)) setState(() => _galat = 'Barang baru tersimpan. Cari namanya di atas untuk memasukkannya.');
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('Barang baru'),
                  ),
                ]),
                for (final b in _hasilCari)
                  ListTile(
                    key: ValueKey('hasil-${b.id}'),
                    dense: true,
                    title: Text(b.nama, style: gayaSelTebal),
                    subtitle: Text('${b.barcode ?? 'tanpa barcode'} · ${b.satuan}'),
                    trailing: const Icon(Icons.add_circle_outline),
                    onTap: () => _tambah(b),
                  ),
              ]),
            ),
            const SizedBox(height: 14),
            if (_baris.isEmpty)
              const Padding(padding: EdgeInsets.all(12), child: Text('Belum ada barang. Cari barang di atas.', style: TextStyle(fontSize: 17, color: Warna.teksPudar)))
            else
              for (final (i, b) in _baris.indexed) _KartuItem(key: ObjectKey(b), no: i + 1, baris: b, onUbah: () => setState(() {}), onHapus: () => setState(() => _baris.removeAt(i))),
            if (_galat != null) ...[const SizedBox(height: 10), KotakPesan(_galat!, jenis: JenisPesan.galat)],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: const ValueKey('kirim-ke-toko'),
                onPressed: _sibuk ? null : () => _kirim(cabang),
                style: FilledButton.styleFrom(minimumSize: const Size(220, 56)),
                child: Text(_sibuk ? 'Mengirim…' : 'Kirim ke toko ${toko.kode}'),
              ),
            ),
            const SizedBox(height: 24),
            Text('Sudah dikirim dari pusat', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            _Riwayat(key: ValueKey('riwayat-$_versi')),
          ]);
        },
      );
}

class _KartuItem extends StatelessWidget {
  const _KartuItem({super.key, required this.no, required this.baris, required this.onUbah, required this.onHapus});
  final int no;
  final _Baris baris;
  final VoidCallback onUbah;
  final VoidCallback onHapus;

  @override
  Widget build(BuildContext context) {
    final b = baris.barang;
    final salah = (baris.jumlah.text.isEmpty && baris.hpp.text.isEmpty) ? null : baris.salah;
    final stokBaru = baris.stok + baris.nJumlah;
    final hppBaru = baris.nJumlah > 0 && baris.hpp.text.isNotEmpty
        ? hppRataRata(stokLama: baris.stok, hppLama: baris.hppSekarang ?? 0, jumlahMasuk: baris.nJumlah, hppMasuk: baris.nHpp)
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('$no. ${b.nama}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
            Text('Stok sekarang ${formatAngka(baris.stok)} ${b.satuan} · HPP ${baris.hppSekarang == null ? '-' : formatRupiah(baris.hppSekarang!)}',
                style: const TextStyle(fontSize: 15, color: Warna.teksPudar)),
            IconButton(key: ValueKey('hapus-item-${b.id}'), onPressed: onHapus, icon: const Icon(Icons.delete_outline, color: Warna.merah)),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 14, runSpacing: 10, children: [
            SizedBox(
              width: 180,
              child: TextField(
                key: ValueKey('jumlah-${b.id}'),
                controller: baris.jumlah,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(fontSize: 18),
                decoration: InputDecoration(labelText: 'Jumlah masuk', suffixText: b.satuan),
                onChanged: (_) => onUbah(),
              ),
            ),
            SizedBox(width: 220, child: InputRupiah(key: ValueKey('hpp-${b.id}'), controller: baris.hpp, label: 'HPP masuk per ${b.satuan}', onChanged: (_) => onUbah())),
            SizedBox(width: 220, child: InputRupiah(key: ValueKey('harga-${b.id}'), controller: baris.harga, label: 'Harga jual per ${b.satuan}', onChanged: (_) => onUbah())),
          ]),
          const SizedBox(height: 8),
          for (final (i, (q, h)) in baris.tingkat.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                SizedBox(
                  width: 160,
                  child: TextField(
                    controller: q,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(fontSize: 18),
                    decoration: InputDecoration(labelText: 'Grosir min.', suffixText: b.satuan),
                    onChanged: (_) => onUbah(),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(width: 220, child: InputRupiah(controller: h, label: 'Harga grosir', onChanged: (_) => onUbah())),
                IconButton(onPressed: () {
                  baris.tingkat.removeAt(i);
                  onUbah();
                }, icon: const Icon(Icons.delete_outline, color: Warna.merah)),
              ]),
            ),
          Row(children: [
            TextButton.icon(
              onPressed: baris.tingkat.length >= 5
                  ? null
                  : () {
                      baris.tingkat.add((TextEditingController(), TextEditingController()));
                      onUbah();
                    },
              icon: const Icon(Icons.add),
              label: const Text('Tambah tingkat grosir'),
            ),
            const Spacer(),
            if (hppBaru != null)
              Text('Perkiraan: stok jadi ${formatAngka(stokBaru)} ${b.satuan}, HPP jadi ${formatRupiah(hppBaru)} (dihitung ulang di toko)',
                  style: const TextStyle(fontSize: 14.5, color: Warna.teksPudar)),
          ]),
          if (salah != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(salah, style: const TextStyle(fontSize: 15, color: Warna.merah, fontWeight: FontWeight.w700))),
        ]),
      ),
    );
  }
}

class _Riwayat extends StatelessWidget {
  const _Riwayat({super.key});
  @override
  Widget build(BuildContext context) => Muat<List<BarangMasukPusat>>(
        ambil: (s) => s.pakai((api) => api.barangMasukPusat()),
        isi: (context, daftar, ulang) => Panel(
          padding: EdgeInsets.zero,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: ulang, icon: const Icon(Icons.refresh), label: const Text('Segarkan'))),
            if (daftar.isEmpty)
              const Padding(padding: EdgeInsets.all(20), child: Text('Belum ada barang masuk yang dikirim dari pusat.', style: TextStyle(fontSize: 17, color: Warna.teksPudar)))
            else
              TabelSederhana(
                kolom: const ['Waktu', 'Toko', 'Faktur', 'Barang', 'Status'],
                lebar: const [3, 3, 3, 6, 4],
                baris: [
                  for (final m in daftar)
                    [
                      Text(waktuLengkap(m.dibuat.toLocal()), style: gayaSel),
                      Text('${m.kodeCabang} · ${m.namaCabang}', style: gayaSel),
                      Text(m.noFaktur, style: gayaSel),
                      Text(m.item.map((i) => '${i.nama} ×${i.jumlah}').join(', '), style: gayaSel, maxLines: 2, overflow: TextOverflow.ellipsis),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                          m.labelStatus,
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: switch (m.status) { 'diterapkan' => Warna.sukses, 'gagal' => Warna.merah, _ => Warna.oranyeTua }),
                        ),
                        if (m.status == 'gagal' && m.pesan != null) Text(m.pesan!, style: const TextStyle(fontSize: 13.5, color: Warna.merah)),
                        if (m.status == 'diterapkan' && m.diterapkanPada != null) Text('di toko ${waktuLengkap(m.diterapkanPada!.toLocal())}', style: const TextStyle(fontSize: 13.5, color: Warna.teksPudar)),
                      ]),
                    ],
                ],
              ),
          ]),
        ),
      );
}
