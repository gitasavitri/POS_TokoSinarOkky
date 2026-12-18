# Aturan Proyek: Program POS Minimarket & Grosir

File ini dibaca oleh asisten AI di VS Code. Ikuti semua aturan di sini.
Kalau ada yang bertentangan dengan permintaan di chat, **tanyakan dulu** ke developer, jangan menebak.

## 1. Gambaran sistem

Ada satu toko utama (kantor pusat) dan beberapa toko kecil (cabang). Setiap toko kecil punya 1 PC.

| Bagian | Dipakai di | Teknologi | Catatan |
|---|---|---|---|
| **Aplikasi Toko** | Tiap toko kecil (1 PC Windows) | Flutter desktop + SQLite | **Wajib jalan tanpa internet.** Login Kasir, SPV, Admin (Admin hanya melihat toko itu). |
| **Server Pusat** | VPS | Node.js + Express + MySQL | Menerima data semua toko, mengirim data barang & harga ke toko. |
| **Aplikasi Pusat** | Toko utama (PC Windows) | Flutter desktop | Login Admin saja. Tidak dipakai untuk berjualan. Mengambil data dari Server Pusat. |

Tidak ada data pelanggan sama sekali (tidak ada nama pelanggan, member, atau piutang).

Perangkat per toko: 1 PC Windows, printer thermal 58 mm (ESC/POS, USB), scanner barcode USB.
**Tidak memakai laci uang**, jadi jangan membuat fitur buka laci.

## 2. Struktur folder

```
pos/
├── AGENTS.md                ← file ini
├── docs/                    ← PDF desain, timeline
├── database/
│   └── schema_toko.sql      ← skema SQLite Aplikasi Toko (sumber kebenaran)
├── app_toko/                ← Flutter, Aplikasi Toko
├── app_pusat/               ← Flutter, Aplikasi Pusat
├── server/                  ← Node.js + Express
└── packages/
    └── pos_core/            ← kode Dart yang dipakai bersama (model, aturan harga, format struk)
```

Logika bisnis (hitung harga grosir, kembalian, HPP, validasi) ditaruh di `packages/pos_core`,
**bukan** di dalam widget/layar, supaya bisa diuji tanpa UI dan dipakai di kedua aplikasi.

## 3. Aturan data (WAJIB, jangan dilanggar)

1. **Semua ID adalah UUID v4 dalam bentuk teks.** Jangan pakai auto-increment. Data dari banyak toko akan digabung di pusat.
2. **Semua uang disimpan sebagai bilangan bulat rupiah** (`INTEGER` di SQLite, `BIGINT` di MySQL, `int` di Dart).
   Jangan pernah memakai `double`/`float`/`REAL` untuk uang, harga, atau HPP.
3. **Jumlah barang adalah bilangan bulat** dalam satuan jualnya (pcs, pak, dus, kg, dst.).
4. **Setiap tabel data toko punya `cabang_id`.**
5. **Data transaksi dan riwayat hanya boleh ditambah, tidak boleh diubah atau dihapus.**
   Ini dijaga trigger di database. Tabelnya: `transaksi`, `transaksi_item`, `pembayaran`, `pembatalan`,
   `retur`, `retur_item`, `mutasi_stok`, `harga_jual`, `harga_grosir`, `hpp_barang`, `shift_tutup`, `log_aktivitas`,
   `kas_shift`, `shift_hitung` (migrasi 002), `shift_belum_dihitung` (migrasi 003), `order_barang`, `order_barang_item` (migrasi 005).
   Koreksi = baris baru, bukan mengubah baris lama.
6. **Stok tidak disimpan sebagai angka yang di-update.** Stok = jumlah semua baris `mutasi_stok` (lihat view `stok_sekarang`).
7. **Waktu disimpan sebagai teks ISO 8601 UTC**, misalnya `2026-11-05T06:09:00Z`. Tampilkan ke pengguna dalam WIB.
8. **PIN dan kata sandi disimpan sebagai hash** (bcrypt atau argon2), tidak pernah teks asli. Jangan pernah menulis PIN/sandi ke log.
9. Setiap perubahan pada data yang harus dikirim ke pusat juga menulis satu baris ke tabel `outbox` **dalam transaksi database yang sama**.
10. Perubahan skema = file migrasi baru bernomor. Jangan mengedit tabel yang sudah dipakai tanpa migrasi.

## 4. Peran dan hak akses

| Boleh… | Kasir | SPV | Admin |
|---|---|---|---|
| Jual & cetak struk | Ya | Ya | Ya |
| Beri diskon, batalkan transaksi | PIN SPV | Ya | Ya |
| Tukar / kembalikan barang (retur) | Ya, ≤ 3 hari dari tanggal struk; lebih → PIN SPV | Ya | Ya |
| Catat barang masuk (stok + HPP) | Ya | Ya | Ya |
| Ubah harga jual & grosir (lewat barang masuk atau Ubah harga), naik maupun turun | Hanya usulan, menunggu SPV/Admin (revisi T) | Langsung berlaku | Langsung berlaku |
| Ubah HPP tanpa barang masuk (layar Ubah harga) | Hanya usulan, menunggu SPV/Admin (revisi U) | Langsung berlaku | Langsung berlaku |
| Setujui / tolak usulan harga atau usulan HPP kasir | Tidak | Ya (Aplikasi Toko) | Ya (Aplikasi Toko; Admin pusat di Aplikasi Pusat) |
| Ubah barang masuk yang sudah terkirim (koreksi) | Tidak (hanya minta) | Ya | Ya |
| Stok opname | Tidak | Ya | Ya |
| Lihat laporan | Tidak | Toko sendiri | Toko sendiri (app toko) / semua (app pusat) |
| Atur printer di PC kasir | Tidak | Ya | Ya |
| Kelola karyawan & hak akses | Tidak | Tidak | Ya |
| Order barang ke toko utama / supplier | Ya | Ya | Ya |
| Impor stok awal dari Excel | Tidak | Ya | Ya |
| Nyalakan mode latihan (dari layar masuk, PIN) | Tidak | Ya | Ya |
| Nonaktifkan / aktifkan lagi barang di toko (Produk & stok) | Tidak | Ya | Ya |
| Cetak label harga rak (Produk & stok) | Tidak | Ya | Ya |

"PIN SPV" artinya kasir tetap bisa melakukannya setelah SPV memasukkan PIN-nya di layar yang sama.
Persetujuan dicatat di `log_aktivitas` dengan id kasir **dan** id SPV.

## 5. Aturan bisnis

**Login & keamanan**
- Kasir/SPV: pilih nama + PIN 6 angka. Salah 5 kali berturut-turut → akun terkunci, hanya Admin yang membuka.
- Admin: nama pengguna + kata sandi (min. 10 karakter) + kode TOTP 6 angka.
- Keluar otomatis setelah 10 menit tidak dipakai.

**Harga**
- Harga jual berlaku = versi **terbaru** (menurut `berlaku_mulai`) di antara harga khusus toko ini dan harga semua toko (`cabang_id IS NULL`).
  Perubahan harga dari Aplikasi Toko (barang masuk / ubah harga) berlaku untuk toko itu saja. Harga dari pusat yang lebih baru menggantikannya.
- Harga grosir bertingkat melekat pada satu versi harga jual (`harga_grosir.harga_jual_id`).
- Saat menjual: pilih tingkat dengan `min_qty` terbesar yang `≤ jumlah` di baris itu. **Harga grosir berlaku untuk seluruh jumlah di baris itu.**
  Contoh: tingkat min 10 = Rp17.000; beli 15 → 15 × Rp17.000.
- Harga grosir harus lebih murah dari harga eceran dan lebih besar dari HPP. Tingkat berikutnya harus `min_qty` lebih besar.
- Ubah harga tanpa barang masuk: wajib pilih alasan. Kasir tidak pernah mengubah harga langsung: ia membuat **usulan harga** (lihat bagian "Usulan harga"). SPV/Admin langsung berlaku.
- Turun lebih dari 10% atau harga ≤ HPP: tetap berlaku di kasir kalau SPV/Admin yang mengubah, tapi layar persetujuan memberi peringatan merah kepada yang memutuskan.
- HPP berubah lewat barang masuk, atau lewat kotak **HPP baru** di layar Ubah harga (revisi U, 18 Des 2026, lihat "Ubah HPP tanpa barang masuk").

**HPP (asumsi, menunggu keputusan pemilik)**
- HPP rata-rata tertimbang per cabang:
  `hpp_baru = (stok_lama × hpp_lama + jumlah_masuk × hpp_masuk) / (stok_lama + jumlah_masuk)`, dibulatkan ke rupiah terdekat.
  Kalau `stok_lama ≤ 0`, `hpp_baru = hpp_masuk`.

**Barang masuk**
- Status: `draft` → `terkirim`. Selama `draft` bebas diubah. Setelah `terkirim`, header dan item terkunci (dijaga trigger).
- Wajib isi nomor faktur. Saat dikirim, dalam satu transaksi database: tulis `mutasi_stok` (jenis `masuk`), `hpp_barang`, `harga_jual` + `harga_grosir` kalau berubah (kalau pengirimnya kasir: baris `usulan_harga` berstatus `menunggu`, harga lama tetap berlaku), `log_aktivitas`, `outbox`.
- Barang datang lagi = catatan barang masuk **baru**.
- Koreksi: kasir membuat `koreksi_barang_masuk` berstatus `menunggu`; SPV/Admin menyetujui → sistem menulis `mutasi_stok` jenis `koreksi` sebesar selisihnya.
- Kategori dipilih dari daftar. Menambah kategori baru: lihat Keputusan terbuka.

**Penjualan & pembayaran**
- Nomor transaksi untuk struk: `TRX-<kode cabang>-<YYMMDD>-<urut 4 digit>`, urut per cabang per hari. ID database tetap UUID.
- Cara bayar: `tunai` (default), `qris`, `kartu`, `transfer`.
- Tunai: uang diterima ≥ total, kembalian = uang diterima − total. Tombol Selesai nonaktif kalau uang kurang.
- Kartu/transfer: wajib nomor referensi.
- Pembatalan = baris di tabel `pembatalan` + `mutasi_stok` jenis `batal_jual` yang mengembalikan stok. Transaksi asli tidak diubah.
- Tahan transaksi disimpan sementara di memori/tabel draft, bukan tabel `transaksi`.

**Tukar / kembalikan barang (revisi F, 11 Nov 2026)**
- Scan barcode nomor transaksi di struk. Hanya barang di transaksi itu; jumlah ≤ dibeli dikurangi yang sudah diretur (dijaga trigger).
- Kasir boleh sendiri, tanpa batas nominal, sampai 3 hari kalender WIB dari tanggal struk; lewat → PIN SPV (`retur.disetujui_oleh`).
- Uang retur selalu **tunai** dari uang kasir shift aktif (`retur.shift_id`), juga untuk transaksi QRIS/kartu/transfer.
- Barang rusak: `retur_item.kembali_ke_stok = 0`, tidak ada `mutasi_stok`.
- Nomor struk retur `RTR-<kode cabang>-<YYMMDD>-<urut 4 digit>`. Struk retur tanpa barcode.
- Tukar barang = retur + transaksi baru dalam satu transaksi database: `retur.transaksi_tukar_id`, potongan di
  `retur.dipotong` = `pembayaran.potongan_retur`. Pembeli membayar selisih; kalau nilai retur lebih besar, sisanya tunai.
  Satu struk tukar. Transaksi tukar tidak bisa dibatalkan.
- Semua retur oleh kasir muncul di "Perlu dicek" SPV/Admin + `log_aktivitas` (aksi `retur`).
- Struk dan pesan bawah struk **tidak boleh** menulis aturan tukar/retur.

**Order barang (revisi G, 11 Nov 2026)**
- Daftar barang toko + stok + stok minimum + saran. Saran = isi sampai **2× stok minimum** kalau stok ≤ minimum
  (ASUMSI, lihat Keputusan terbuka). "Perlu order" = habis atau hampir habis (sama dengan Cek stok & harga).
- Nomor order `ORD-<kode cabang>-<YYMMDD>-<urut 4 digit>`, urut per cabang per hari WIB. Order tidak mengubah stok.
- Hasil: PDF "Surat Pesanan Barang" + Excel di `Documents\POS-Order`. Order disimpan di PC toko (`order_barang`), BELUM
  dikirim ke pusat (hanya `log_aktivitas` aksi `buat_order`). Kirim order ke pusat lewat aplikasi menyusul.

**Salin daftar barang (revisi I)**
- Aplikasi Pusat → Toko & perangkat → "Salin dari toko lain": tulis `barang_cabang` toko tujuan (lewat tabel `perubahan`,
  ikut sinkron ke PC toko). Stok TIDAK ikut. Stok minimum ikut dari toko asal. Barang yang belum punya harga di toko
  tujuan memakai harga + grosir terbaru toko asal (`harga_jual.cabang_id` = toko tujuan, sumber `pusat`).

**Impor stok awal dari Excel (revisi J)**
- Hanya SPV/Admin, lewat Barang masuk. Kolom: Barcode, Nama barang, Kategori, Satuan, Jumlah, HPP, Harga jual.
- Hasilnya SATU barang masuk biasa (terkirim & terkunci): stok, HPP rata-rata, harga, barang baru masuk `barang_cabang`.
- Barcode yang sudah ada: hanya stok/HPP/harga; nama/kategori/satuan tidak diubah. Baris salah ditandai dan dilewati.

**Usulan harga dari kasir (revisi T, migrasi 006)**
- Perubahan harga oleh kasir (barang masuk / Ubah harga, naik atau turun, termasuk harga pertama barang baru) → baris `usulan_harga`
  (`status = 'menunggu'`, snapshot harga lama, HPP, tingkat grosir sebagai JSON `[[min_qty, harga], ...]`) + `outbox`, dalam transaksi yang sama.
  Stok dan HPP barang masuk tetap langsung masuk; harga lama tetap berlaku di kasir sampai disetujui.
- SPV/Admin memutuskan di Aplikasi Toko ("Persetujuan harga" / "Perlu dicek"); Admin pusat di Aplikasi Pusat. **Yang memutuskan lebih dulu yang berlaku**;
  keputusan kedua ditolak (`alasanTidakBolehMemutuskan`, server membalas 409). Kasir tidak boleh memutuskan.
- Disetujui = baris baru `harga_jual` (+ `harga_grosir`) dengan `dibuat_oleh` = kasir pengusul dan `disetujui_oleh` = pemutus, sumber sama dengan usulan; label rak masuk antrean.
  Dari pusat: server menulis `harga_jual` khusus toko itu lalu mengubah usulan (tabel `perubahan`), PC toko menerapkan saat sinkron tanpa menulis `outbox`.
- `usulan_harga` tidak bisa dihapus dan hanya boleh di-UPDATE sekali: dari `menunggu` ke `disetujui`/`ditolak` (trigger). Keputusan tercatat di `log_aktivitas` (`usulan_harga`, `usulan_harga_disetujui`, `usulan_harga_ditolak`).
- Pemberitahuan: tombol manual "Kirim ke WA" membuka WhatsApp dengan pesan terisi (`wa.me`, tanpa nomor, pengirim memilih penerima). **Tidak ada pengiriman otomatis** dan tidak memakai layanan berbayar.
- Batas diketahui: kalau PC toko offline dan SPV memutuskan di toko sementara Admin pusat memutuskan hal berbeda, yang sampai ke server lebih dulu yang berlaku di server; tampilan PC toko yang kalah tidak diubah.

**Ubah HPP tanpa barang masuk (revisi U, 18 Des 2026, migrasi 007)**
- Permintaan pemilik: HPP kadang berubah karena info baru walau stok tidak bertambah. Dikerjakan di layar Ubah harga (kotak "HPP baru") dan, menyusul, di Aplikasi Pusat.
- Tanpa kolom alasan. Alasan harga jual tetap wajib, tapi hanya kalau harga jual atau grosir ikut berubah.
- SPV/Admin: langsung berlaku = baris BARU di `hpp_barang` (`ref_id` NULL) + `outbox` + `log_aktivitas` (`ubah_hpp`), satu transaksi. Riwayat HPP tidak diubah.
- Kasir: baris `usulan_hpp` (`status = 'menunggu'`) + `outbox` + log (`usulan_hpp`). HPP lama tetap berlaku sampai SPV/Admin menyetujui
  (`usulan_hpp_disetujui` / `usulan_hpp_ditolak`; disetujui = baris baru `hpp_barang` dengan `ref_id` = id usulan). Aturan siapa memutuskan sama dengan usulan harga:
  yang lebih dulu yang berlaku, kasir tidak boleh memutuskan. `usulan_hpp` tidak bisa dihapus dan hanya boleh di-UPDATE sekali (trigger).
- Stok tidak berubah. Laba transaksi lama tidak berubah (`transaksi_item.hpp_satuan` menyimpan HPP saat dijual). Nilai stok dan penjualan berikutnya memakai HPP baru;
  rata-rata tertimbang di barang masuk berikutnya mulai dari HPP baru itu.
- HPP baru tidak boleh minus dan harus beda dari HPP sekarang. HPP baru di atas atau sama dengan harga jual hanya diberi peringatan, bukan dilarang.
- Usulan HPP dihitung bersama usulan harga di "Perlu dicek" dan tampil di layar Persetujuan harga.
- Perubahan HPP dan harga di satu layar disimpan dalam satu transaksi (`HargaRepo.simpanPerubahan`).

**Nonaktifkan barang (Produk & stok)**
- Tidak ada yang dihapus. Nonaktif = `barang_cabang.aktif = 0` untuk toko itu: barang hilang dari kasir, pencarian, dan daftar Produk & stok
  (view `barang_toko`). Stok, harga, HPP, dan riwayat penjualan tetap. Hanya SPV/Admin; kasir tidak boleh.
- Dalam satu transaksi: ubah `barang_cabang` + `outbox` + `log_aktivitas` (`nonaktifkan_barang` / `aktifkan_barang`). Ikut sinkron ke pusat.
- Aktifkan lagi: filter "Barang nonaktif" di Produk & stok, atau lewat Barang masuk dengan barcode yang sama (otomatis aktif).
- Barang yang sudah punya riwayat tidak pernah dihapus permanen.

**Label harga rak (Produk & stok → Cetak label)**
- Hanya SPV/Admin. Pilih barang sendiri-sendiri, "Pilih semua yang tampil", atau saring per kategori. Hanya barang yang sudah punya harga.
- Isi label: **nama barang dan harga jual eceran saja**. Tanpa harga grosir, HPP, stok, satuan, atau tanggal.
- Ke printer struk: satu label per potongan (dimajukan lalu dipotong). Nama huruf 2× lebar (maks. 2 baris), harga huruf 3× lebar kalau muat
  (sampai 10 karakter, mis. `Rp 100.000`), jutaan 2×. Lebih dari 50 label meminta konfirmasi.
- Ke PDF (A4, 3 kolom × 8 baris) di `Documents\POS-Label`. Mode latihan: tiap label/halaman bertulisan LATIHAN.
- Tidak mengubah data, jadi tidak menulis `outbox` atau `log_aktivitas`. Terpisah dari antrean "Label rak perlu dicetak ulang" di Ubah harga.

**Mode latihan**
- File database terpisah `pos_toko_latihan.db` (salinan barang, harga, HPP, stok, akun, pengaturan printer; TANPA
  alamat server/token). Tidak ada sinkron dan cadangan. Data asli tetap sinkron di belakang.
- Pita oranye "MODE LATIHAN" di semua layar. Semua cetakan bertulisan `LATIHAN - BUKAN STRUK ASLI`; struk latihan
  **tanpa barcode** (nomor TRX latihan bisa sama dengan nomor asli).
- Aplikasi dibuka ulang → selalu data asli. "Hapus data latihan" = hapus file lalu salin ulang dari data asli.

**Struk**
- Kertas 58 mm, 32 karakter per baris, dicetak dengan perintah ESC/POS.
- Isi: nama toko, cabang, alamat, no. transaksi, tanggal (WIB), kasir, daftar barang (`qty x harga`, tanda `*G` untuk harga grosir), total, bayar, kembali, pesan bawah struk, barcode nomor transaksi.

## 6. Cara bekerja (untuk AI)

- Kerjakan **satu tugas kecil per permintaan**. Jangan menulis banyak fitur sekaligus.
- Sebelum menulis kode, sebutkan file yang akan diubah dan rencananya dalam beberapa baris.
- Setiap logika uang, stok, harga grosir, HPP, dan hak akses **wajib punya unit test**.
- Jangan menambah dependency/package baru tanpa menyebutkan nama dan alasannya dulu.
- Jangan mengubah `database/schema_toko.sql` atau aturan di file ini tanpa diminta.
- Jangan memakai data asli toko di kode, test, atau contoh. Pakai data contoh.
- Kalau sebuah aturan di sini tidak jelas atau belum diputuskan, **berhenti dan tanyakan**.

## 7. Keputusan yang sudah diambil (5 Nov 2026)

- **Sumber barang: dua-duanya.** Toko kecil menerima barang dari toko utama dan dari supplier luar.
  Toko utama dicatat sebagai `supplier` dengan `jenis = 'toko_utama'`. Toko utama tidak berjualan lewat program ini, jadi stoknya tidak dilacak.
- **Harga: sama di semua toko untuk sekarang.** Harga dibuat dengan `harga_jual.cabang_id = NULL`.
  Nanti bisa dibuat beda per toko dengan menambah baris ber-`cabang_id`, tanpa mengubah skema.
- **Barang tiap toko bisa berbeda.** Daftar barang yang dijual per toko ada di tabel `barang_cabang`.
  Layar kasir dan pencarian hanya menampilkan barang dari view `barang_toko` untuk toko itu.
  Barang baru dari barang masuk otomatis ditambahkan ke `barang_cabang` toko tersebut.
- **Internet: ada di toko kecil.** Sinkronisasi otomatis tetap dipakai, tapi kasir tetap wajib bisa jalan saat internet putus.
- **Tidak memakai laci uang.**
- **Toko kecil pertama buka akhir November 2026.**
- **Server (11 Nov 2026): di PC Windows toko, bukan VPS.** Sementara satu PC = server + kasir; 1–2 bulan lagi kasir
  pindah ke komputer sendiri. Alamat `http://` hanya boleh untuk localhost/IP jaringan lokal; dari luar wajib https
  (Cloudflare Tunnel). Lihat `docs/PANDUAN-SERVER-TOKO.md`.

## 8. Keputusan terbuka (jangan diasumsikan sendiri)

- [ ] Cara menghitung HPP (sementara: rata-rata tertimbang)
- [ ] Siapa boleh menambah kategori (saran: Admin saja)
- [ ] Batas penurunan harga yang diberi peringatan di layar persetujuan (sementara: 10%)
- [ ] Rumus saran order (sementara: isi sampai 2× stok minimum)
