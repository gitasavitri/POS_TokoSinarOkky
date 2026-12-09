import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pos_core/pos_core.dart';

import '../../data/model.dart';
import '../../layanan/aplikasi.dart';
import '../../layanan/dokumen.dart';
import '../../layanan/sistem.dart';
import '../komponen/umum.dart';
import '../tema.dart';
import 'order.dart' show SimpanDokumen, muatHurufPdf;

/// Bawaan: simpan PDF label ke Documents\POS-Label.
Future<String> simpanDiFolderLabel(String namaFile, Uint8List isi) async {
  final folder = await folderDokumen('POS-Label');
  final f = File('$folder${Platform.pathSeparator}$namaFile');
  await f.writeAsBytes(isi, flush: true);
  return f.path;
}

/// Cara menyimpan & membuka PDF label. Diganti di uji tampilan (tanpa menulis ke Documents).
@visibleForTesting
SimpanDokumen simpanDokumenLabel = simpanDiFolderLabel;
@visibleForTesting
Future<String?> Function(String path) bukaFileLabel = bukaDenganProgramBawaan;

/// Di atas jumlah ini, cetak ke printer struk meminta konfirmasi (kertas bisa cepat habis).
const batasKonfirmasiLabel = 50;

/// Pilih barang lalu cetak label harga rak (nama + harga) ke printer struk atau simpan sebagai PDF.
/// Hanya SPV/Admin ([Izin.cetakLabelHarga]).
Future<void> bukaCetakLabel(BuildContext context) => showDialog<void>(context: context, builder: (_) => const DialogCetakLabel());

class DialogCetakLabel extends StatefulWidget {
  const DialogCetakLabel({super.key});
  @override
  State<DialogCetakLabel> createState() => _DialogCetakLabelState();
}

class _DialogCetakLabelState extends State<DialogCetakLabel> {
  final _kata = TextEditingController();
  List<DetailBarang> _semua = [];
  List<Kategori> _kategori = [];
  int _tanpaHarga = 0;
  String? _kategoriId;
  final _dipilih = <String>{};
  bool _sibuk = false;

  @override
  void initState() {
    super.initState();
    final app = context.app;
    final daftar = app.katalog.daftarToko(app.cabang.id);
    _kategori = app.katalog.kategori();
    _semua = [for (final b in daftar) if (b.harga != null) b];
    _tanpaHarga = daftar.length - _semua.length;
  }

  @override
  void dispose() {
    _kata.dispose();
    super.dispose();
  }

  /// Barang yang tampil sesuai pencarian dan kategori.
  List<DetailBarang> get _tampil {
    final k = _kata.text.trim().toLowerCase();
    return [
      for (final b in _semua)
        if ((_kategoriId == null || b.kategoriId == _kategoriId) &&
            (k.isEmpty || b.nama.toLowerCase().contains(k) || (b.barcode ?? '').startsWith(k)))
          b,
    ];
  }

  /// Label yang dipilih, urut seperti daftar.
  List<LabelHarga> get _label => [
        for (final b in _semua)
          if (_dipilih.contains(b.id)) LabelHarga(nama: b.nama, harga: b.harga!.eceran),
      ];

  void _pilihSemuaTampil(bool pilih) => setState(() {
        for (final b in _tampil) {
          pilih ? _dipilih.add(b.id) : _dipilih.remove(b.id);
        }
      });

  Future<void> _cetak() async {
    final label = _label;
    if (label.isEmpty || _sibuk) return;
    final app = context.app;
    if (label.length > batasKonfirmasiLabel) {
      final lanjut = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text('Cetak ${label.length} label?', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: const Text('Printer struk akan mencetak label satu per satu dan kertas bisa cepat habis. Cek kertas cukup, atau pilih Simpan PDF.',
              style: TextStyle(fontSize: 17)),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(d, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text('Cetak ${label.length} label')),
          ],
        ),
      );
      if (lanjut != true || !mounted) return;
    }
    setState(() => _sibuk = true);
    try {
      final byte = BytesBuilder();
      for (final l in label) {
        final baris = susunLabelHarga(l);
        byte.add(cetakBaris(app.latihan ? tandaiLatihan(baris) : baris, majuAkhir: 4, potongKertas: app.potongKertas));
      }
      final galat = await app.kirimKePrinter(byte.takeBytes(), sudahDitandai: true);
      if (!mounted) return;
      tampilkanPesan(context, galat ?? '${label.length} label dicetak.', galat: galat != null);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  Future<void> _simpanPdf() async {
    final label = _label;
    if (label.isEmpty || _sibuk) return;
    final app = context.app;
    setState(() => _sibuk = true);
    try {
      final pdf = await pdfLabelHarga(label, huruf: await muatHurufPdf(), latihan: app.latihan, namaToko: app.cabang.namaToko);
      final n = DateTime.now();
      final jam = '${n.hour.toString().padLeft(2, '0')}${n.minute.toString().padLeft(2, '0')}';
      final path = await simpanDokumenLabel('${app.latihan ? 'LATIHAN-' : ''}Label-harga-${kodeTanggal(n)}-$jam.pdf', pdf);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text('PDF ${label.length} label tersimpan', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 560,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Disimpan di:', style: TextStyle(fontSize: 15.5, color: Warna.teksPudar)),
              SelectableText(path, style: const TextStyle(fontSize: 15, fontFamily: fontMono)),
              const SizedBox(height: 10),
              const KotakPesan('Buka PDF lalu cetak (Ctrl+P) di kertas A4 dan gunting, atau kirim file PDF-nya.'),
            ]),
          ),
          actions: [
            OutlinedButton.icon(
              onPressed: () async {
                final g = await bukaFileLabel(File(path).parent.path);
                if (g != null && d.mounted) tampilkanPesan(d, g, galat: true);
              },
              icon: const Icon(Icons.folder_open),
              label: const Text('Buka folder'),
            ),
            FilledButton.icon(
              onPressed: () async {
                final g = await bukaFileLabel(path);
                if (g != null && d.mounted) tampilkanPesan(d, g, galat: true);
              },
              icon: const Icon(Icons.picture_as_pdf),
              label: const Text('Buka PDF'),
            ),
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Selesai')),
          ],
        ),
      );
    } catch (e) {
      if (mounted) tampilkanPesan(context, 'Gagal membuat PDF: ${pesanGalat(e)}', galat: true);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tampil = _tampil;
    final semuaTerpilih = tampil.isNotEmpty && tampil.every((b) => _dipilih.contains(b.id));
    final adaTerpilih = tampil.any((b) => _dipilih.contains(b.id));
    final n = _dipilih.length;
    return AlertDialog(
      title: const Text('Cetak label harga rak', style: TextStyle(fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 760,
        height: 520,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: TextField(
                key: const ValueKey('cari-label'),
                controller: _kata,
                autofocus: true,
                style: const TextStyle(fontSize: 18),
                decoration: const InputDecoration(hintText: 'Cari nama atau barcode', prefixIcon: Icon(Icons.search)),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 230,
              child: DropdownButtonFormField<String?>(
                key: const ValueKey('kategori-label'),
                initialValue: _kategoriId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Kategori'),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Semua kategori')),
                  for (final k in _kategori) DropdownMenuItem<String?>(value: k.id, child: Text(k.nama, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _kategoriId = v),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Checkbox(
              key: const ValueKey('pilih-semua-label'),
              tristate: true,
              value: semuaTerpilih ? true : (adaTerpilih ? null : false),
              onChanged: tampil.isEmpty ? null : (_) => _pilihSemuaTampil(!semuaTerpilih),
            ),
            Expanded(
              child: Text('Pilih semua yang tampil (${tampil.length})', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
            ),
            TextButton(onPressed: n == 0 ? null : () => setState(_dipilih.clear), child: const Text('Kosongkan pilihan')),
          ]),
          const Divider(height: 1),
          Expanded(
            child: tampil.isEmpty
                ? const Center(child: Text('Tidak ada barang.', style: TextStyle(fontSize: 17, color: Warna.teksPudar)))
                : ListView.builder(
                    itemCount: tampil.length,
                    itemBuilder: (_, i) {
                      final b = tampil[i];
                      return CheckboxListTile(
                        key: ValueKey('label-${b.id}'),
                        dense: true,
                        value: _dipilih.contains(b.id),
                        onChanged: (v) => setState(() => v == true ? _dipilih.add(b.id) : _dipilih.remove(b.id)),
                        title: Text(b.nama, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                        subtitle: Text(b.kategoriNama, style: const TextStyle(fontSize: 14)),
                        secondary: Text(formatRupiah(b.harga!.eceran), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                        controlAffinity: ListTileControlAffinity.leading,
                      );
                    },
                  ),
          ),
          if (_tanpaHarga > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('$_tanpaHarga barang belum punya harga, tidak ditampilkan.', style: const TextStyle(fontSize: 14.5, color: Warna.teksPudar)),
            ),
        ]),
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Text('$n dipilih', key: const ValueKey('jumlah-label'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ),
        OutlinedButton(onPressed: _sibuk ? null : () => Navigator.pop(context), child: const Text('Tutup')),
        OutlinedButton.icon(
          key: const ValueKey('cetak-label-pdf'),
          onPressed: n == 0 || _sibuk ? null : _simpanPdf,
          icon: const Icon(Icons.picture_as_pdf),
          label: Text('Simpan PDF ($n)'),
        ),
        FilledButton.icon(
          key: const ValueKey('cetak-label-printer'),
          onPressed: n == 0 || _sibuk ? null : _cetak,
          icon: const Icon(Icons.print),
          label: Text('Cetak ke printer ($n)'),
        ),
      ],
    );
  }
}
