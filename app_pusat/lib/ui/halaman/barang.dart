import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pos_core/pos_core.dart';
import 'package:pos_ui/pos_ui.dart';

import '../../data/model.dart';
import '../../layanan/sesi.dart';
import '../komponen.dart';

/// Barang semua toko + harga pusat (berlaku untuk semua toko).
class IsiBarang extends StatefulWidget {
  const IsiBarang({super.key});
  @override
  State<IsiBarang> createState() => _IsiBarangState();
}

class _IsiBarangState extends State<IsiBarang> {
  final _kata = TextEditingController();
  String _cari = '';
  int _versi = 0;

  void _segarkan() => setState(() => _versi++);

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _kata,
                style: const TextStyle(fontSize: 19),
                decoration: const InputDecoration(hintText: 'Cari nama atau barcode, lalu Enter', prefixIcon: Icon(Icons.search)),
                onSubmitted: (v) => setState(() => _cari = v),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: () async {
                if (await dialogBarang(context, null)) _segarkan();
              },
              icon: const Icon(Icons.add),
              label: const Text('Barang baru'),
            ),
            const SizedBox(width: 10),
            OutlinedButton(onPressed: () => _dialogKembar(context), child: const Text('Barcode kembar')),
          ]),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 24),
          child: Text('Harga pusat berlaku di SEMUA toko dan menggantikan harga lama toko. Klik barang untuk mengubah harga.',
              style: TextStyle(fontSize: 15.5, color: Warna.teksPudar)),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Muat<List<BarangPusat>>(
            key: ValueKey('$_cari $_versi'),
            ambil: (s) => s.pakai((api) => api.barang(kata: _cari)),
            isi: (context, daftar, _) => ListView(padding: const EdgeInsets.fromLTRB(24, 0, 24, 24), children: [
              Panel(
                padding: EdgeInsets.zero,
                child: daftar.isEmpty
                    ? const Padding(padding: EdgeInsets.all(20), child: Text('Tidak ada barang.', style: TextStyle(fontSize: 17, color: Warna.teksPudar)))
                    : TabelSederhana(
                        kolom: const ['Barang', 'Kategori', 'Harga pusat', 'Grosir', 'HPP tertinggi', 'Stok semua toko', ''],
                        lebar: const [6, 3, 3, 4, 3, 3, 3],
                        rataKanan: const {2, 4, 5},
                        onTap: (i) async {
                          if (await dialogHarga(context, daftar[i])) _segarkan();
                        },
                        baris: [
                          for (final b in daftar)
                            [
                              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(b.nama, style: gayaSelTebal),
                                Text('${b.barcode ?? 'tanpa barcode'} · ${b.satuan} · dijual di ${b.jumlahToko} toko',
                                    style: const TextStyle(fontSize: 14, color: Warna.teksPudar)),
                              ]),
                              Text(b.kategori, style: gayaSel),
                              Text(b.harga == null ? 'harga toko' : formatRupiah(b.harga!.eceran),
                                  style: b.harga == null ? const TextStyle(fontSize: 15, color: Warna.teksPudar) : gayaSelTebal),
                              Text(
                                b.harga == null || b.harga!.grosir.isEmpty ? '-' : b.harga!.grosir.map((t) => '≥${t.minQty}: ${formatAngka(t.harga)}').join('\n'),
                                style: const TextStyle(fontSize: 15),
                              ),
                              Text(b.hppTertinggi == null ? '-' : formatRupiah(b.hppTertinggi!), style: gayaSel),
                              Text('${formatAngka(b.stokTotal)} ${b.satuan}', style: gayaSel),
                              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                                OutlinedButton(
                                  key: ValueKey('toko-barang-${b.id}'),
                                  style: OutlinedButton.styleFrom(minimumSize: const Size(48, 44)),
                                  onPressed: () async {
                                    await showDialog<void>(context: context, builder: (_) => _DialogTokoBarang(barang: b, sesi: context.sesi));
                                    _segarkan();
                                  },
                                  child: Text('${b.jumlahToko} toko'),
                                ),
                                IconButton(
                                  tooltip: 'Ubah data barang',
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () async {
                                    if (await dialogBarang(context, b)) _segarkan();
                                  },
                                ),
                              ]),
                            ],
                        ],
                      ),
              ),
              if (daftar.length >= 200)
                const Padding(padding: EdgeInsets.only(top: 8), child: Text('Hanya 200 barang pertama. Persempit pencarian.', style: TextStyle(color: Warna.teksPudar))),
            ]),
          ),
        ),
      ]);
}

/// Ubah harga jual (semua toko) dan/atau HPP (toko terpilih) dalam satu simpan. Mengembalikan true kalau tersimpan.
Future<bool> dialogHarga(BuildContext context, BarangPusat b) async {
  final hasil = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _DialogHarga(barang: b, sesi: context.sesi));
  return hasil ?? false;
}

class _DialogHarga extends StatefulWidget {
  const _DialogHarga({required this.barang, required this.sesi});
  final BarangPusat barang;
  final Sesi sesi;
  @override
  State<_DialogHarga> createState() => _DialogHargaState();
}

class _DialogHargaState extends State<_DialogHarga> {
  late final _eceran = TextEditingController(text: widget.barang.harga == null ? '' : formatAngka(widget.barang.harga!.eceran));
  late final List<(TextEditingController, TextEditingController)> _tingkat = [
    for (final t in widget.barang.harga?.grosir ?? const <TingkatGrosir>[]) (TextEditingController(text: '${t.minQty}'), TextEditingController(text: formatAngka(t.harga))),
  ];
  final _hpp = TextEditingController();
  String? _alasan;
  String? _galat;
  bool _sibuk = false;
  bool _grosirTerbuka = false;
  bool _pilihToko = false;
  List<TokoBarang>? _toko;
  final _dipilih = <String>{};

  @override
  void initState() {
    super.initState();
    _muatToko();
  }

  Future<void> _muatToko() async {
    try {
      final semua = await widget.sesi.pakai((api) => api.tokoBarang(widget.barang.id));
      if (!mounted) return;
      setState(() {
        _toko = [for (final t in semua) if (t.dijual) t];
        _dipilih.addAll(_toko!.map((t) => t.cabangId));
      });
    } on GalatServer catch (e) {
      if (mounted) setState(() => _galat = e.pesan);
    }
  }

  List<TingkatGrosir> get _grosir => [for (final (q, h) in _tingkat) TingkatGrosir(minQty: bacaAngka(q.text), harga: bacaAngka(h.text))];
  int? get _hppBaru => _hpp.text.trim().isEmpty ? null : bacaAngka(_hpp.text);

  RencanaUbahHargaHpp get _rencana => rencanaUbahHargaHpp(
        eceranLama: widget.barang.harga?.eceran,
        grosirLama: widget.barang.harga?.grosir ?? const [],
        eceran: bacaAngka(_eceran.text),
        grosir: _grosir,
        alasan: _alasan,
        hppBaru: _hppBaru,
        jumlahTokoHpp: _dipilih.length,
        hppTertinggi: widget.barang.hppTertinggi,
      );

  Future<void> _simpan() async {
    final r = _rencana;
    if (r.galat != null) return setState(() => _galat = r.galat);
    setState(() {
      _sibuk = true;
      _galat = null;
    });
    try {
      final h = await widget.sesi.pakai((api) => api.ubahHargaDanHpp(
            barangId: widget.barang.id,
            eceran: r.ubahHarga ? bacaAngka(_eceran.text) : null,
            grosir: r.ubahHarga ? _grosir : null,
            alasan: r.ubahHarga ? _alasan : null,
            hppBaru: r.ubahHpp ? _hppBaru : null,
            cabangIds: r.ubahHpp ? _dipilih.toList() : null,
          ));
      if (!mounted) return;
      Navigator.pop(context, true);
      final bagian = [
        if (h.hargaDiubah) 'Harga baru dikirim ke semua toko (± 1–2 menit).',
        if (h.hppDiubah > 0) 'HPP diubah di ${h.hppDiubah} toko.',
        if (h.hppDilewati > 0) '${h.hppDilewati} toko dilewati (HPP sudah sama).',
        ...h.peringatan,
      ];
      tampilkanPesan(context, bagian.join(' '));
    } on GalatServer catch (e) {
      setState(() => _galat = e.pesan);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  Widget _grosirEditor(BarangPusat b) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, (q, h)) in _tingkat.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              SizedBox(
                width: 130,
                child: TextField(
                  controller: q,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() => _galat = null),
                  style: const TextStyle(fontSize: 18),
                  decoration: InputDecoration(labelText: 'Min. jumlah', suffixText: b.satuan),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: InputRupiah(controller: h, label: 'Harga per ${b.satuan}', onChanged: (_) => setState(() => _galat = null))),
              IconButton(onPressed: () => setState(() => _tingkat.removeAt(i)), icon: const Icon(Icons.delete_outline, color: Warna.merah)),
            ]),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _tingkat.length >= 5 ? null : () => setState(() => _tingkat.add((TextEditingController(), TextEditingController()))),
            icon: const Icon(Icons.add),
            label: const Text('Tambah tingkat grosir'),
          ),
        ),
      ]);

  Widget _bagianToko() {
    final toko = _toko;
    if (toko == null) return const Text('Memuat daftar toko…', style: TextStyle(color: Warna.teksPudar));
    if (toko.isEmpty) return const Text('Barang ini belum dijual di toko mana pun.', style: TextStyle(color: Warna.teksPudar));
    final ringkas = _dipilih.length == toko.length ? 'Semua toko (${toko.length})' : '${_dipilih.length} dari ${toko.length} toko';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(border: Border.all(color: Warna.garis), borderRadius: BorderRadius.circular(8)),
        child: Row(children: [
          Expanded(child: Text(ringkas, style: const TextStyle(fontSize: 17))),
          TextButton(key: const ValueKey('pilih-toko'), onPressed: () => setState(() => _pilihToko = !_pilihToko), child: Text(_pilihToko ? 'Tutup' : 'Pilih toko')),
        ]),
      ),
      if (_pilihToko) ...[
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const ValueKey('pilih-semua-toko'),
            onPressed: () => setState(() {
              if (_dipilih.length == toko.length) {
                _dipilih.clear();
              } else {
                _dipilih.addAll(toko.map((t) => t.cabangId));
              }
            }),
            child: Text(_dipilih.length == toko.length ? 'Kosongkan semua' : 'Pilih semua'),
          ),
        ),
        for (final t in toko)
          SwitchListTile(
            key: ValueKey('toko-${t.cabangId}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: _dipilih.contains(t.cabangId),
            title: Text('${t.kode} · ${t.nama}', style: const TextStyle(fontSize: 17)),
            onChanged: (v) => setState(() {
              _galat = null;
              v ? _dipilih.add(t.cabangId) : _dipilih.remove(t.cabangId);
            }),
          ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.barang;
    final eceran = bacaAngka(_eceran.text);
    final hppAcuan = _hppBaru ?? b.hppTertinggi;
    final r = _rencana;
    return AlertDialog(
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Ubah harga & HPP', style: TextStyle(fontWeight: FontWeight.w800)),
        Text(b.nama, style: const TextStyle(fontSize: 16, color: Warna.teksPudar, fontWeight: FontWeight.w400)),
      ]),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InputRupiah(controller: _eceran, label: 'Harga jual per ${b.satuan}', onChanged: (_) => setState(() => _galat = null)),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('atur-grosir'),
                onPressed: () => setState(() => _grosirTerbuka = !_grosirTerbuka),
                child: Text(_grosirTerbuka ? 'Tutup harga grosir' : (_tingkat.isEmpty ? 'Atur harga grosir' : 'Harga grosir (${_tingkat.length} tingkat)')),
              ),
            ),
            if (_grosirTerbuka) _grosirEditor(b),
            const SizedBox(height: 6),
            InputRupiah(
              key: const ValueKey('hpp-baru'),
              controller: _hpp,
              label: 'HPP baru (kosongkan kalau tidak diubah)',
              onChanged: (_) => setState(() => _galat = null),
            ),
            if (hppAcuan != null && eceran > 0 && eceran <= hppAcuan)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: KotakPesan('Harga jual sama dengan atau di bawah HPP: toko akan rugi.', jenis: JenisPesan.perhatian),
              ),
            if (r.ubahHarga) ...[
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                key: const ValueKey('alasan'),
                initialValue: _alasan,
                decoration: const InputDecoration(labelText: 'Alasan ubah harga'),
                items: [for (final a in alasanUbahHarga) DropdownMenuItem(value: a, child: Text(a))],
                onChanged: (v) => setState(() {
                  _alasan = v;
                  _galat = null;
                }),
              ),
            ],
            const SizedBox(height: 14),
            const Text('HPP berlaku di', style: TextStyle(fontSize: 14, color: Warna.teksPudar)),
            const SizedBox(height: 4),
            _bagianToko(),
            if (_galat != null) ...[const SizedBox(height: 12), KotakPesan(_galat!, jenis: JenisPesan.galat)],
          ]),
        ),
      ),
      actions: [
        OutlinedButton(onPressed: _sibuk ? null : () => Navigator.pop(context, false), child: const Text('Batal')),
        FilledButton(onPressed: _sibuk ? null : _simpan, child: Text(_sibuk ? 'Menyimpan…' : 'Simpan')),
      ],
    );
  }
}

/// Tambah barang baru (null) atau ubah data barang. Mengembalikan true kalau tersimpan.
Future<bool> dialogBarang(BuildContext context, BarangPusat? b) async {
  final sesi = context.sesi;
  final List<Kategori> kategori;
  try {
    kategori = await sesi.pakai((api) => api.kategori());
  } on GalatServer catch (e) {
    if (context.mounted) tampilkanPesan(context, e.pesan, galat: true);
    return false;
  }
  if (!context.mounted) return false;
  final hasil = await showDialog<bool>(context: context, builder: (_) => _DialogBarang(barang: b, kategori: kategori, sesi: sesi));
  return hasil ?? false;
}

class _DialogBarang extends StatefulWidget {
  const _DialogBarang({required this.barang, required this.kategori, required this.sesi});
  final BarangPusat? barang;
  final List<Kategori> kategori;
  final Sesi sesi;
  @override
  State<_DialogBarang> createState() => _DialogBarangState();
}

class _DialogBarangState extends State<_DialogBarang> {
  late final _nama = TextEditingController(text: widget.barang?.nama);
  late final _barcode = TextEditingController(text: widget.barang?.barcode);
  late final _satuan = TextEditingController(text: widget.barang?.satuan ?? 'pcs');
  late String? _kategori = widget.barang?.kategoriId;
  late bool _aktif = widget.barang?.aktif ?? true;
  late final List<Kategori> _daftarKategori = [...widget.kategori];
  String? _galat;

  Future<void> _tambahKategori() async {
    final c = TextEditingController();
    final nama = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Kategori baru'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(labelText: 'Nama kategori')),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(d), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('Tambah')),
        ],
      ),
    );
    if (nama == null || nama.isEmpty) return;
    try {
      await widget.sesi.pakai((api) => api.tambahKategori(nama));
      final baru = await widget.sesi.pakai((api) => api.kategori());
      setState(() {
        _daftarKategori
          ..clear()
          ..addAll(baru);
        _kategori = baru.where((k) => k.nama.toLowerCase() == nama.toLowerCase()).firstOrNull?.id ?? _kategori;
      });
    } on GalatServer catch (e) {
      setState(() => _galat = e.pesan);
    }
  }

  Future<void> _simpan() async {
    if (_kategori == null) return setState(() => _galat = 'Pilih kategori.');
    try {
      await widget.sesi.pakai((api) => api.simpanBarang(
            id: widget.barang?.id,
            barcode: _barcode.text.trim().isEmpty ? null : _barcode.text.trim(),
            nama: _nama.text,
            kategoriId: _kategori!,
            satuan: _satuan.text,
            aktif: _aktif,
          ));
      if (mounted) Navigator.pop(context, true);
    } on GalatServer catch (e) {
      setState(() => _galat = e.pesan);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.barang == null ? 'Barang baru' : 'Ubah data barang', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 560,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: _nama, style: const TextStyle(fontSize: 18), decoration: const InputDecoration(labelText: 'Nama barang')),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: TextField(controller: _barcode, style: const TextStyle(fontSize: 18), decoration: const InputDecoration(labelText: 'Barcode (boleh kosong)'))),
              const SizedBox(width: 12),
              SizedBox(width: 150, child: TextField(controller: _satuan, style: const TextStyle(fontSize: 18), decoration: const InputDecoration(labelText: 'Satuan'))),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _kategori,
                  decoration: const InputDecoration(labelText: 'Kategori'),
                  items: [for (final k in _daftarKategori) DropdownMenuItem(value: k.id, child: Text(k.nama))],
                  onChanged: (v) => setState(() => _kategori = v),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(onPressed: _tambahKategori, child: const Text('+ Kategori')),
            ]),
            if (widget.barang != null)
              SwitchListTile(
                value: _aktif,
                onChanged: (v) => setState(() => _aktif = v),
                contentPadding: EdgeInsets.zero,
                title: const Text('Masih dijual', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                subtitle: const Text('Matikan untuk menyembunyikan barang dari kasir di semua toko'),
              ),
            const SizedBox(height: 6),
            const Text('Barang baru muncul di kasir toko setelah toko mencatat barang masuk untuk barang ini.',
                style: TextStyle(fontSize: 14.5, color: Warna.teksPudar)),
            if (_galat != null) ...[const SizedBox(height: 12), KotakPesan(_galat!, jenis: JenisPesan.galat)],
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          FilledButton(onPressed: _simpan, child: const Text('Simpan')),
        ],
      );
}

Future<void> _dialogKembar(BuildContext context) => showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Barcode kembar', style: TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 640,
          child: Muat<List<BarangKembar>>(
            ambil: (s) => s.pakai((api) => api.barangKembar()),
            isi: (context, daftar, _) => daftar.isEmpty
                ? const Text('Tidak ada barcode kembar.', style: TextStyle(fontSize: 17))
                : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Text(
                      'Terjadi kalau dua toko membuat barang baru dengan barcode sama saat offline. '
                      'Ubah barcode salah satunya (atau nonaktifkan) lewat tombol ubah di daftar barang.',
                      style: TextStyle(fontSize: 15, color: Warna.teksPudar),
                    ),
                    const SizedBox(height: 12),
                    for (final k in daftar) Text('${k.barcode} · ${k.nama} · dibuat ${formatTanggal(k.dibuat)}', style: const TextStyle(fontSize: 16)),
                  ]),
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Tutup'))],
      ),
    );

/// Pilih toko mana yang menjual barang ini. Barang yang tidak dijual dihilangkan dari kasir toko itu; stok, harga, dan riwayat tetap.
class _DialogTokoBarang extends StatefulWidget {
  const _DialogTokoBarang({required this.barang, required this.sesi});
  final BarangPusat barang;
  final Sesi sesi;
  @override
  State<_DialogTokoBarang> createState() => _DialogTokoBarangState();
}

class _DialogTokoBarangState extends State<_DialogTokoBarang> {
  late Future<List<TokoBarang>> _f = widget.sesi.pakai((api) => api.tokoBarang(widget.barang.id));
  String? _galat;
  String? _sibuk;

  Future<void> _atur(TokoBarang t, bool dijual) async {
    setState(() {
      _sibuk = t.cabangId;
      _galat = null;
    });
    try {
      await widget.sesi.pakai((api) => api.aturBarangToko(cabangId: t.cabangId, barangId: widget.barang.id, dijual: dijual));
      if (mounted) {
        final baru = widget.sesi.pakai((api) => api.tokoBarang(widget.barang.id));
        setState(() {
          _f = baru;
        });
      }
    } on GalatServer catch (e) {
      if (mounted) setState(() => _galat = e.pesan);
    } finally {
      if (mounted) setState(() => _sibuk = null);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Dijual di toko mana: ${widget.barang.nama}', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 520,
          child: FutureBuilder<List<TokoBarang>>(
            future: _f,
            builder: (context, s) {
              if (s.hasError) return KotakPesan('Gagal memuat: ${pesanGalat(s.error!)}', jenis: JenisPesan.galat);
              if (!s.hasData) return const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()));
              return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text(
                  'Yang dimatikan hilang dari kasir dan pencarian toko itu. Stok, harga, dan riwayat penjualannya tetap tersimpan. Sampai ke PC toko otomatis (±1 menit).',
                  style: TextStyle(fontSize: 15, color: Warna.teksPudar),
                ),
                const SizedBox(height: 8),
                for (final t in s.data!)
                  SwitchListTile(
                    key: ValueKey('dijual-${t.cabangId}'),
                    title: Text('${t.kode} · ${t.nama}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    subtitle: Text(t.dijual ? 'Dijual' : (t.pernahAda ? 'Tidak dijual' : 'Belum pernah ada di toko ini')),
                    value: t.dijual,
                    onChanged: _sibuk != null ? null : (v) => _atur(t, v),
                  ),
                if (_galat != null) ...[const SizedBox(height: 8), KotakPesan(_galat!, jenis: JenisPesan.galat)],
              ]);
            },
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Selesai'))],
      );
}
