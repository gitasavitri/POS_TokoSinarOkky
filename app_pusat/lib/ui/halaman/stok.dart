import 'package:flutter/material.dart';
import 'package:pos_core/pos_core.dart';
import 'package:pos_ui/pos_ui.dart';

import '../../data/model.dart';
import '../../layanan/sesi.dart';
import '../komponen.dart';

/// Stok & HPP per barang di satu toko (sesuai data terakhir yang dikirim PC toko).
class IsiStok extends StatefulWidget {
  const IsiStok({super.key});
  @override
  State<IsiStok> createState() => _IsiStokState();
}

class _IsiStokState extends State<IsiStok> {
  String? _cabangId;
  String _cari = '';
  bool _hanyaMenipis = false;
  int _versi = 0;

  @override
  Widget build(BuildContext context) => Muat<List<CabangPusat>>(
        ambil: (s) => s.pakai((api) => api.cabang()),
        isi: (context, cabang, _) {
          if (cabang.isEmpty) {
            return const Padding(padding: EdgeInsets.all(24), child: KotakPesan('Belum ada toko yang terdaftar.', jenis: JenisPesan.info));
          }
          final id = _cabangId ?? cabang.first.id;
          final info = cabang.firstWhere((c) => c.id == id);
          final (teks, warna) = statusSinkron(info.terakhirSinkron, DateTime.now());
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
              child: Wrap(spacing: 14, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                PilihCabang(cabang: cabang, nilai: id, bolehSemua: false, onUbah: (v) => setState(() => _cabangId = v)),
                SizedBox(
                  width: 360,
                  child: TextField(
                    style: const TextStyle(fontSize: 18),
                    decoration: const InputDecoration(hintText: 'Cari barang, lalu Enter', prefixIcon: Icon(Icons.search), isDense: true),
                    onSubmitted: (v) => setState(() => _cari = v),
                  ),
                ),
                FilterChip(
                  label: const Text('Hanya stok hampir habis', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  selected: _hanyaMenipis,
                  onSelected: (v) => setState(() => _hanyaMenipis = v),
                ),
                Text('Data dari toko: $teks', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: warna)),
              ]),
            ),
            Expanded(
              child: Muat<List<StokBarang>>(
                key: ValueKey('$id $_cari $_versi'),
                ambil: (s) => s.pakai((api) => api.stok(id, kata: _cari)),
                isi: (context, semua, _) {
                  final daftar = _hanyaMenipis ? semua.where((b) => b.menipis || b.stok <= 0).toList() : semua;
                  return ListView(padding: const EdgeInsets.fromLTRB(24, 8, 24, 24), children: [
                    Panel(
                      padding: EdgeInsets.zero,
                      child: daftar.isEmpty
                          ? const Padding(padding: EdgeInsets.all(20), child: Text('Tidak ada barang.', style: TextStyle(fontSize: 17, color: Warna.teksPudar)))
                          : TabelSederhana(
                              kolom: const ['Barang', 'Stok', 'Stok minimum', 'HPP', 'Status', ''],
                              lebar: const [6, 2, 2, 2, 2, 2],
                              rataKanan: const {1, 2, 3},
                              baris: [
                                for (final b in daftar)
                                  [
                                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(b.nama, style: gayaSelTebal),
                                      Text(b.barcode ?? 'tanpa barcode', style: const TextStyle(fontSize: 14, color: Warna.teksPudar)),
                                    ]),
                                    Text('${formatAngka(b.stok)} ${b.satuan}',
                                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: b.stok <= 0 ? Warna.merah : (b.menipis ? Warna.oranye : Warna.teks))),
                                    Text(b.stokMinimum == 0 ? '-' : '${b.stokMinimum}', style: gayaSel),
                                    Text(b.hpp == null ? '-' : formatRupiah(b.hpp!), style: gayaSel),
                                    Lencana.status(!b.aktif ? 'Nonaktif' : (b.stok <= 0 ? 'Habis' : (b.menipis ? 'Menipis' : 'Aman'))),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: OutlinedButton(
                                        key: ValueKey('ubah-hpp-${b.id}'),
                                        onPressed: () async {
                                          final ok = await showDialog<bool>(context: context, builder: (_) => _DialogUbahHpp(barang: b, cabang: info, sesi: context.sesi));
                                          if (ok == true && mounted) setState(() => _versi++);
                                        },
                                        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 44)),
                                        child: const Text('Ubah HPP'),
                                      ),
                                    ),
                                  ],
                              ],
                            ),
                    ),
                  ]);
                },
              ),
            ),
          ]);
        },
      );
}

/// Ubah HPP satu barang di satu toko tanpa barang masuk. Stok tidak berubah; tanpa alasan.
class _DialogUbahHpp extends StatefulWidget {
  const _DialogUbahHpp({required this.barang, required this.cabang, required this.sesi});
  final StokBarang barang;
  final CabangPusat cabang;
  final Sesi sesi;
  @override
  State<_DialogUbahHpp> createState() => _DialogUbahHppState();
}

class _DialogUbahHppState extends State<_DialogUbahHpp> {
  late final _hpp = TextEditingController();
  String? _galat;
  bool _sibuk = false;

  int? get _nilai => _hpp.text.trim().isEmpty ? null : bacaAngka(_hpp.text);

  Future<void> _simpan() async {
    final baru = _nilai;
    if (baru == null) return setState(() => _galat = 'Isi HPP baru.');
    final salah = alasanHppTidakValid(hppBaru: baru, hppLama: widget.barang.hpp);
    if (salah != null) return setState(() => _galat = salah);
    setState(() {
      _sibuk = true;
      _galat = null;
    });
    try {
      await widget.sesi.pakai((api) => api.ubahHpp(cabangId: widget.cabang.id, barangId: widget.barang.id, hppBaru: baru));
      if (!mounted) return;
      Navigator.pop(context, true);
      tampilkanPesan(context, 'HPP ${widget.barang.nama} disimpan. Sampai ke PC toko ${widget.cabang.kode} otomatis (±1 menit).');
    } on GalatServer catch (e) {
      setState(() => _galat = e.pesan);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.barang;
    final baru = _nilai;
    return AlertDialog(
      title: Text('Ubah HPP ${b.nama}', style: const TextStyle(fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Toko ${widget.cabang.kode} · ${widget.cabang.nama}', style: const TextStyle(fontSize: 16, color: Warna.teksPudar)),
          const SizedBox(height: 12),
          Text('HPP sekarang: ${b.hpp == null ? '-' : formatRupiah(b.hpp!)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          InputRupiah(key: const ValueKey('hpp-baru'), controller: _hpp, label: 'HPP baru per ${b.satuan}', onChanged: (_) => setState(() => _galat = null)),
          const SizedBox(height: 10),
          const Text(
            'Stok tidak berubah. HPP baru dipakai untuk penjualan berikutnya; laba transaksi yang sudah terjadi tidak ikut berubah. Tercatat otomatis di log.',
            style: TextStyle(fontSize: 15, color: Warna.teksPudar),
          ),
          if (_galat != null) ...[const SizedBox(height: 10), KotakPesan(_galat!, jenis: JenisPesan.galat)],
        ]),
      ),
      actions: [
        TextButton(onPressed: _sibuk ? null : () => Navigator.pop(context, false), child: const Text('Batal')),
        FilledButton(key: const ValueKey('simpan-hpp'), onPressed: _sibuk || baru == null ? null : _simpan, child: Text(_sibuk ? 'Menyimpan…' : 'Simpan')),
      ],
    );
  }
}
