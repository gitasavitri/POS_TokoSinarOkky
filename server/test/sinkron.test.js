// Test dengan MySQL sungguhan (database sementara) lewat HTTP, seperti dipakai Aplikasi Toko & Aplikasi Pusat.
import assert from 'node:assert/strict';
import { after, before, describe, test } from 'node:test';

import { buatApp } from '../src/app.js';
import { kodeTotp } from '../src/keamanan.js';
import { ambilPerubahan } from '../src/sinkron.js';
import { buatAdminPusat, databaseUji, item, itemSetup, penjualanContoh, tokoContoh } from './bantu.js';

const db = await databaseUji();
const lewati = db.lewati ?? false;

describe('Server Pusat', { skip: lewati }, () => {
  let server, alamat, admin, tokenAdmin;
  const A = tokoContoh('A01');
  const B = tokoContoh('B02');
  const perangkat = {};

  async function minta(metode, jalur, { token, isi } = {}) {
    const r = await fetch(alamat + jalur, {
      method: metode,
      headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
      body: isi === undefined ? undefined : JSON.stringify(isi),
    });
    return { status: r.status, isi: await r.json() };
  }

  /** Perubahan untuk toko, dengan jam dimajukan supaya jeda aman 30 detik terlewati. */
  const ambil = (toko, sejak = 0) =>
    ambilPerubahan(db.pool, { id: perangkat[toko].perangkat_id, cabang_id: (toko === 'A' ? A : B).cabang.id }, sejak, 500, new Date(Date.now() + 60_000));

  before(async () => {
    const app = buatApp(db.pool, { catatGalat: () => {} });
    await new Promise((ok) => {
      server = app.listen(0, '127.0.0.1', ok);
    });
    alamat = `http://127.0.0.1:${server.address().port}`;
    admin = await buatAdminPusat(db.pool);
  });

  after(async () => {
    server?.close();
    await db.tutup();
  });

  test('sehat', async () => {
    const r = await minta('GET', '/api/sehat');
    assert.equal(r.status, 200);
    assert.equal(r.isi.ok, true);
  });

  test('Admin pusat: sandi + kode TOTP; satu pesan untuk semua kegagalan', async () => {
    const salahKode = await minta('POST', '/api/pusat/masuk', { isi: { nama_pengguna: admin.namaPengguna, sandi: admin.sandi, kode: '000000' } });
    assert.equal(salahKode.status, 401);
    const salahSandi = await minta('POST', '/api/pusat/masuk', { isi: { nama_pengguna: admin.namaPengguna, sandi: 'salah-sandinya', kode: kodeTotp(admin.rahasia) } });
    assert.equal(salahSandi.isi.galat, salahKode.isi.galat);
    const ok = await minta('POST', '/api/pusat/masuk', { isi: { nama_pengguna: admin.namaPengguna, sandi: admin.sandi, kode: kodeTotp(admin.rahasia) } });
    assert.equal(ok.status, 200, JSON.stringify(ok.isi));
    tokenAdmin = ok.isi.token;
    assert.equal((await minta('GET', '/api/pusat/saya', { token: tokenAdmin })).isi.nama, 'Admin Pusat');
    assert.equal((await minta('GET', '/api/pusat/saya')).status, 401, 'tanpa token ditolak');
  });

  test('daftarkan PC toko A dan B dengan kode sekali pakai', async () => {
    for (const [nama, d] of [['A', A], ['B', B]]) {
      const kode = (await minta('POST', '/api/pusat/kode-pendaftaran', { token: tokenAdmin })).isi.kode;
      const r = await minta('POST', '/api/perangkat/daftar', { isi: { kode, nama_perangkat: `PC ${nama}`, cabang: d.cabang } });
      assert.equal(r.status, 201, JSON.stringify(r.isi));
      perangkat[nama] = r.isi;
      const ulang = await minta('POST', '/api/perangkat/daftar', { isi: { kode, cabang: d.cabang } });
      assert.equal(ulang.status, 403, 'kode tidak bisa dipakai dua kali');
    }
    const kode = (await minta('POST', '/api/pusat/kode-pendaftaran', { token: tokenAdmin })).isi.kode;
    const kodeKembar = tokoContoh('A01');
    const r = await minta('POST', '/api/perangkat/daftar', { isi: { kode, cabang: kodeKembar.cabang } });
    assert.equal(r.status, 409, 'kode cabang A01 sudah dipakai toko lain');
  });

  test('kirim data setup + penjualan; kiriman ulang tidak dobel', async () => {
    const jual = penjualanContoh(A);
    const semua = [...itemSetup(A), ...jual.item];
    const r = await minta('POST', '/api/sinkron/kirim', { token: perangkat.A.token, isi: { item: semua } });
    assert.equal(r.status, 200);
    assert.deepEqual(r.isi.ditolak, []);
    assert.equal(r.isi.diterima.length, semua.length);

    const ulang = await minta('POST', '/api/sinkron/kirim', { token: perangkat.A.token, isi: { item: semua } });
    assert.equal(ulang.isi.diterima.length, semua.length);
    const [[{ n }]] = await db.pool.query('SELECT COUNT(*) AS n FROM transaksi');
    assert.equal(n, 1);
    const [[p]] = await db.pool.query('SELECT totp_secret FROM pengguna WHERE id = ?', [A.admin.id]);
    assert.equal(p.totp_secret, null, 'rahasia TOTP admin toko tidak disimpan di server');
  });

  test('kas keluar/masuk dan hitungan tutup shift ikut terkirim; toko B tidak bisa menulisnya untuk toko A', async () => {
    // Hanya shift-nya (tanpa transaksi) supaya laporan & stok di test lain tidak berubah.
    const jual = penjualanContoh(A, { no: 2, waktu: '2026-10-01T04:00:00Z' });
    const kas = {
      id: crypto.randomUUID(), cabang_id: A.cabang.id, shift_id: jual.shift.id, jenis: 'keluar', jumlah: 120000,
      keterangan: 'Bayar titipan kue', dibuat_oleh: A.kasir.id, disetujui_oleh: A.admin.id, created_at: '2026-10-01T04:10:00Z',
    };
    const hitung = {
      id: crypto.randomUUID(), cabang_id: A.cabang.id, shift_id: jual.shift.id, ke: 1, kas_dihitung: 300000, kas_sistem: 335000,
      selisih: -35000, dihitung_oleh: A.kasir.id, disetujui_oleh: null, created_at: '2026-10-01T05:00:00Z',
    };
    const r = await minta('POST', '/api/sinkron/kirim', {
      token: perangkat.A.token,
      isi: { item: [item('shift', jual.shift), item('kas_shift', kas), item('shift_hitung', hitung)] },
    });
    assert.deepEqual(r.isi.ditolak, []);
    const [[k]] = await db.pool.query('SELECT jumlah, disetujui_oleh FROM kas_shift WHERE id = ?', [kas.id]);
    assert.equal(Number(k.jumlah), 120000);
    assert.equal(k.disetujui_oleh, A.admin.id);
    const [[h]] = await db.pool.query('SELECT selisih FROM shift_hitung WHERE id = ?', [hitung.id]);
    assert.equal(Number(h.selisih), -35000);
    await assert.rejects(db.pool.query('UPDATE kas_shift SET jumlah = 1'), /tidak boleh diubah/);
    await assert.rejects(db.pool.query('DELETE FROM shift_hitung'), /tidak boleh dihapus/);

    const palsu = await minta('POST', '/api/sinkron/kirim', {
      token: perangkat.B.token,
      isi: { item: [item('kas_shift', { ...kas, id: crypto.randomUUID() })] },
    });
    assert.equal(palsu.isi.diterima.length, 0);
    assert.match(palsu.isi.ditolak[0].alasan, /bukan milik cabang/);
  });

  test('shift "Belum dihitung" + hitungan amplop SPV ikut terkirim; toko B tidak bisa menulisnya untuk toko A', async () => {
    const jual = penjualanContoh(A, { no: 3, waktu: '2026-10-02T04:00:00Z' });
    const belum = {
      shift_id: jual.shift.id, cabang_id: A.cabang.id, kas_sistem: 845000, modal_ditinggal: 200000,
      label_amplop: 'Kasir A · 02/10 11.00–16.05', ditutup_oleh: A.kasir.id, ditutup_pada: '2026-10-02T09:05:00Z',
    };
    const hitung = {
      id: crypto.randomUUID(), cabang_id: A.cabang.id, shift_id: jual.shift.id, ke: 1, kas_dihitung: 830000, kas_sistem: 845000,
      selisih: -15000, dihitung_oleh: A.admin.id, disetujui_oleh: null, created_at: '2026-10-03T02:00:00Z',
    };
    const r = await minta('POST', '/api/sinkron/kirim', {
      token: perangkat.A.token,
      isi: { item: [item('shift', jual.shift), item('shift_belum_dihitung', belum, belum.shift_id), item('shift_hitung', hitung)] },
    });
    assert.deepEqual(r.isi.ditolak, []);
    const [[b]] = await db.pool.query('SELECT kas_sistem, modal_ditinggal FROM shift_belum_dihitung WHERE shift_id = ?', [jual.shift.id]);
    assert.equal(Number(b.kas_sistem), 845000);
    assert.equal(Number(b.modal_ditinggal), 200000);
    await assert.rejects(db.pool.query('UPDATE shift_belum_dihitung SET kas_sistem = 1'), /tidak boleh diubah/);
    await assert.rejects(db.pool.query('DELETE FROM shift_belum_dihitung'), /tidak boleh dihapus/);

    const palsu = await minta('POST', '/api/sinkron/kirim', {
      token: perangkat.B.token,
      isi: { item: [(() => { const x = { ...belum, shift_id: crypto.randomUUID() }; return item('shift_belum_dihitung', x, x.shift_id); })()] },
    });
    assert.equal(palsu.isi.diterima.length, 0);
    assert.match(palsu.isi.ditolak[0].alasan, /bukan milik cabang/);
  });

  test('toko B tidak bisa menulis data toko A, dan tidak bisa membuat harga untuk semua toko', async () => {
    await minta('POST', '/api/sinkron/kirim', { token: perangkat.B.token, isi: { item: itemSetup(B) } });
    const palsu = { ...penjualanContoh(A, { no: 99 }) };
    const hargaSemua = { ...B.harga, id: crypto.randomUUID(), cabang_id: null };
    const adminPusatPalsu = { ...B.admin, id: crypto.randomUUID(), cabang_id: null };
    const r = await minta('POST', '/api/sinkron/kirim', {
      token: perangkat.B.token,
      isi: { item: [palsu.item[1], item('harga_jual', hargaSemua), item('pengguna', adminPusatPalsu), item('transaksi_item', { ...palsu.ti, id: crypto.randomUUID(), transaksi_id: crypto.randomUUID() })] },
    });
    assert.equal(r.isi.diterima.length, 0);
    assert.equal(r.isi.ditolak.length, 4);
    assert.match(r.isi.ditolak[0].alasan, /bukan milik cabang/);
    assert.match(r.isi.ditolak[3].alasan, /induk belum ada/);
  });

  test('barang master: versi lebih baru menang, versi lama diabaikan', async () => {
    const baru = { ...A.barang, nama: 'Gula Pasir Premium 1 kg', updated_at: '2026-11-05T05:00:00Z' };
    const lama = { ...A.barang, nama: 'Nama Lama', updated_at: '2026-11-05T01:00:00Z' };
    await minta('POST', '/api/sinkron/kirim', { token: perangkat.A.token, isi: { item: [item('barang', baru), item('barang', lama)] } });
    const [[b]] = await db.pool.query('SELECT nama FROM barang WHERE id = ?', [A.barang.id]);
    assert.equal(b.nama, 'Gula Pasir Premium 1 kg');
  });

  test('ambil: toko B menerima barang A (katalog bersama) tapi bukan harga khusus toko A; tidak menerima kirimannya sendiri', async () => {
    const r = await ambil('B');
    const tabel = r.perubahan.map((p) => `${p.tabel}:${p.baris.id ?? p.baris.barang_id}`);
    assert.ok(tabel.includes(`barang:${A.barang.id}`));
    assert.ok(!tabel.includes(`harga_jual:${A.harga.id}`));
    assert.ok(!tabel.includes(`barang:${B.barang.id}`), 'barang kirimannya sendiri tidak dikirim balik');
    const barangA = r.perubahan.find((p) => p.baris.id === A.barang.id).baris;
    assert.equal(barangA.kategori_nama, 'Sembako', 'nama kategori ikut untuk dicocokkan di toko');
    const adminPusat = r.perubahan.find((p) => p.tabel === 'pengguna' && p.baris.id === admin.id);
    assert.ok(adminPusat, 'akun Admin pusat ikut (dibutuhkan sebagai pembuat harga pusat)');
    assert.equal(adminPusat.baris.sandi_hash, '!');
    assert.equal(adminPusat.baris.totp_secret, undefined);
    assert.ok(!r.perubahan.some((p) => p.tabel === 'pengguna' && p.baris.cabang_id === A.cabang.id), 'akun toko A tidak dikirim ke B');
    assert.equal(r.masih_ada, false);
    const lagi = await ambil('B', r.kursor);
    assert.equal(lagi.perubahan.length, 0, 'kursor maju; tidak ada yang dikirim dua kali');
  });

  test('perubahan yang lebih muda dari 30 detik belum dikirim', async () => {
    const r = await ambilPerubahan(db.pool, { id: perangkat.B.perangkat_id, cabang_id: B.cabang.id }, 0, 500, new Date());
    assert.equal(r.perubahan.length, 0);
  });

  test('salin daftar barang dari toko A ke toko B (revisi I): stok tidak ikut, harga toko A disalin bila B belum punya', async () => {
    const tanpaToken = await minta('POST', '/api/pusat/salin-daftar-barang', { isi: { ke_cabang_id: B.cabang.id, dari_cabang_id: A.cabang.id } });
    assert.equal(tanpaToken.status, 401);
    const sama = await minta('POST', '/api/pusat/salin-daftar-barang', { token: tokenAdmin, isi: { ke_cabang_id: B.cabang.id, dari_cabang_id: B.cabang.id } });
    assert.equal(sama.status, 400);

    const { kursor } = await ambil('B');
    const [[mutasiSebelum]] = await db.pool.query('SELECT COUNT(*) AS n FROM mutasi_stok WHERE cabang_id = ?', [B.cabang.id]);
    const r = await minta('POST', '/api/pusat/salin-daftar-barang', { token: tokenAdmin, isi: { ke_cabang_id: B.cabang.id, dari_cabang_id: A.cabang.id } });
    assert.equal(r.status, 200, JSON.stringify(r.isi));
    assert.deepEqual(r.isi, { ditambah: 1, sudah_ada: 0, harga_disalin: 1 });

    const [[bc]] = await db.pool.query('SELECT aktif, stok_minimum FROM barang_cabang WHERE cabang_id = ? AND barang_id = ?', [B.cabang.id, A.barang.id]);
    assert.deepEqual(bc, { aktif: 1, stok_minimum: 5 }, 'stok minimum ikut dari toko A');
    const [[mutasiSesudah]] = await db.pool.query('SELECT COUNT(*) AS n FROM mutasi_stok WHERE cabang_id = ?', [B.cabang.id]);
    assert.equal(mutasiSesudah.n, mutasiSebelum.n, 'stok tidak ikut');

    const p = await ambil('B', kursor);
    const bcB = p.perubahan.find((x) => x.tabel === 'barang_cabang' && x.baris.barang_id === A.barang.id);
    assert.equal(bcB?.baris.cabang_id, B.cabang.id, 'daftar barang terkirim ke PC toko B');
    const hj = p.perubahan.find((x) => x.tabel === 'harga_jual' && x.baris.barang_id === A.barang.id);
    assert.equal(hj?.baris.cabang_id, B.cabang.id);
    assert.equal(hj.baris.harga, A.harga.harga);
    assert.equal(hj.baris.sumber, 'pusat');
    const g = p.perubahan.find((x) => x.tabel === 'harga_grosir' && x.baris.harga_jual_id === hj.baris.id);
    assert.equal(g?.baris.min_qty, 10);
    assert.ok((await ambil('A')).perubahan.every((x) => x.baris.cabang_id !== B.cabang.id), 'toko A tidak menerima data toko B');

    const ulang = await minta('POST', '/api/pusat/salin-daftar-barang', { token: tokenAdmin, isi: { ke_cabang_id: B.cabang.id, dari_cabang_id: A.cabang.id } });
    assert.deepEqual(ulang.isi, { ditambah: 0, sudah_ada: 1, harga_disalin: 0 }, 'aman diulang');

    // Toko baru C (belum punya barang): "semua barang" = semua barang aktif, stok minimum 0, tanpa harga.
    const C = tokoContoh('C03');
    await db.pool.query('INSERT INTO cabang (id, kode, nama, alamat, pesan_struk, aktif, created_at, updated_at) VALUES (?,?,?,?,?,?,?,?)', [
      C.cabang.id, 'C03', 'Contoh C03', '', '', 1, C.cabang.created_at, C.cabang.updated_at,
    ]);
    const semua = await minta('POST', '/api/pusat/salin-daftar-barang', { token: tokenAdmin, isi: { ke_cabang_id: C.cabang.id, dari_cabang_id: null } });
    assert.equal(semua.status, 200, JSON.stringify(semua.isi));
    const [[jumlahBarang]] = await db.pool.query('SELECT COUNT(*) AS n FROM barang WHERE aktif = 1');
    assert.deepEqual(semua.isi, { ditambah: jumlahBarang.n, sudah_ada: 0, harga_disalin: 0 });
    const [[minC]] = await db.pool.query('SELECT MAX(stok_minimum) AS m FROM barang_cabang WHERE cabang_id = ?', [C.cabang.id]);
    assert.equal(minC.m, 0);
    const [[log]] = await db.pool.query("SELECT COUNT(*) AS n FROM log_aktivitas WHERE aksi = 'salin_daftar_barang'");
    assert.equal(log.n, 3);
  });

  test('harga pusat: dicek aturan grosir, lalu dikirim ke semua toko', async () => {
    const salah = await minta('POST', '/api/pusat/harga', {
      token: tokenAdmin,
      isi: { barang_id: A.barang.id, harga: 18000, grosir: [{ min_qty: 10, harga: 16000 }], alasan: 'Harga supplier naik' },
    });
    assert.equal(salah.status, 400);
    assert.match(salah.isi.galat, /HPP/);

    const { kursor } = await ambil('A');
    const ok = await minta('POST', '/api/pusat/harga', {
      token: tokenAdmin,
      isi: { barang_id: A.barang.id, harga: 18000, grosir: [{ min_qty: 10, harga: 17500 }, { min_qty: 50, harga: 17200 }], alasan: 'Harga supplier naik' },
    });
    assert.equal(ok.status, 201, JSON.stringify(ok.isi));
    for (const toko of ['A', 'B']) {
      const r = await ambil(toko, toko === 'A' ? kursor : 0);
      const hj = r.perubahan.find((p) => p.tabel === 'harga_jual' && p.baris.id === ok.isi.harga_jual_id);
      assert.ok(hj, `toko ${toko} menerima harga pusat`);
      assert.equal(hj.baris.cabang_id, null);
      assert.equal(hj.baris.sumber, 'pusat');
      const g = r.perubahan.filter((p) => p.tabel === 'harga_grosir' && p.baris.harga_jual_id === ok.isi.harga_jual_id);
      assert.deepEqual(g.map((x) => x.baris.min_qty), [10, 50]);
      const iHarga = r.perubahan.indexOf(hj);
      assert.ok(r.perubahan.indexOf(g[0]) > iHarga, 'grosir datang sesudah harga induknya');
    }
  });

  test('laporan gabungan: per cabang + total, transaksi batal tidak dihitung', async () => {
    const jualB = penjualanContoh(B, { qty: 2, harga: 17500, waktu: '2026-11-05T04:00:00Z' });
    const batalB = penjualanContoh(B, { qty: 3, harga: 17500, waktu: '2026-11-05T04:10:00Z', no: 2 });
    const pembatalan = { transaksi_id: batalB.trx.id, alasan: 'Salah input', diminta_oleh: B.kasir.id, disetujui_oleh: B.admin.id, created_at: '2026-11-05T04:11:00Z' };
    const retur = { id: crypto.randomUUID(), transaksi_id: jualB.trx.id, alasan: 'Kemasan sobek', total_kembali: 17500, diproses_oleh: B.admin.id, created_at: '2026-11-05T04:20:00Z' };
    const returItem = { id: crypto.randomUUID(), retur_id: retur.id, transaksi_item_id: jualB.ti.id, qty: 1, kembali_ke_stok: 0 };
    const r = await minta('POST', '/api/sinkron/kirim', {
      token: perangkat.B.token,
      isi: { item: [...jualB.item, ...batalB.item, item('pembatalan', pembatalan, batalB.trx.id), item('retur', retur), item('retur_item', returItem)] },
    });
    assert.deepEqual(r.isi.ditolak, []);

    const q = '?dari=2026-11-04T17:00:00Z&sampai=2026-11-05T17:00:00Z';
    const s = (await minta('GET', `/api/pusat/ringkasan${q}`, { token: tokenAdmin })).isi;
    const a = s.per_cabang.find((c) => c.kode === 'A01');
    const b = s.per_cabang.find((c) => c.kode === 'B02');
    assert.equal(a.penjualan_bersih, 15 * 17000);
    assert.equal(a.laba_kotor, 15 * (17000 - 16200));
    assert.equal(b.penjualan_bersih, 2 * 17500 - 17500, 'dikurangi retur');
    assert.equal(b.laba_kotor, 2 * (17500 - 16200) - (17500 - 16200), 'laba retur ikut dikurangi');
    assert.equal(b.total_retur, 17500);
    assert.equal(b.jumlah_transaksi, 1);
    assert.equal(b.jumlah_batal, 1);
    assert.equal(s.total.penjualan_bersih, 15 * 17000 + 17500);
    assert.ok(Number.isInteger(s.total.penjualan_bersih), 'uang dikembalikan sebagai bilangan bulat');

    const harian = (await minta('GET', `/api/pusat/penjualan-harian${q}`, { token: tokenAdmin })).isi;
    assert.deepEqual(harian, [{ tanggal: '2026-11-05', total: 15 * 17000 + 2 * 17500, transaksi: 2 }]);
    const stok = (await minta('GET', `/api/pusat/stok?cabang_id=${A.cabang.id}`, { token: tokenAdmin })).isi;
    assert.equal(stok[0].stok, -15);
    const trx = (await minta('GET', `/api/pusat/transaksi${q}&cabang_id=${B.cabang.id}`, { token: tokenAdmin })).isi;
    assert.equal(trx.length, 2);
    assert.equal(trx.filter((t) => t.batal).length, 1);
    const salahRentang = await minta('GET', '/api/pusat/ringkasan?dari=kemarin&sampai=hari-ini', { token: tokenAdmin });
    assert.equal(salahRentang.status, 400);
  });

  test('tukar barang (revisi F): kolom retur baru tersimpan, tunai dikurangi potongan tukar', async () => {
    const waktu = '2026-11-07T03:00:00Z';
    const asal = penjualanContoh(B, { qty: 2, harga: 17500, waktu, no: 11 });
    const baru = penjualanContoh(B, { qty: 3, harga: 17500, waktu: '2026-11-07T03:30:00Z', no: 12 });
    // Bayar 3 × 17.500 − potongan 17.500 = 35.000 tunai.
    const bayarBaru = { ...baru.bayar, jumlah_diterima: 35000, kembalian: 0, potongan_retur: 17500 };
    const retur = {
      id: crypto.randomUUID(), transaksi_id: asal.trx.id, alasan: 'Mau rasa lain', total_kembali: 17500, diproses_oleh: B.kasir.id,
      created_at: '2026-11-07T03:30:00Z', cabang_id: B.cabang.id, no_retur: 'RTR-B02-261107-0001', shift_id: baru.shift.id,
      disetujui_oleh: null, transaksi_tukar_id: baru.trx.id, dipotong: 17500,
    };
    const returItem = { id: crypto.randomUUID(), retur_id: retur.id, transaksi_item_id: asal.ti.id, qty: 1, kembali_ke_stok: 1 };
    const kiriman = [...asal.item, ...baru.item.filter((x) => x.tabel !== 'pembayaran'), item('pembayaran', bayarBaru), item('retur', retur), item('retur_item', returItem)];
    const r = await minta('POST', '/api/sinkron/kirim', { token: perangkat.B.token, isi: { item: kiriman } });
    assert.deepEqual(r.isi.ditolak, []);
    const [[tersimpan]] = await db.pool.query('SELECT no_retur, dipotong, transaksi_tukar_id FROM retur WHERE id = ?', [retur.id]);
    assert.deepEqual({ ...tersimpan, dipotong: Number(tersimpan.dipotong) }, { no_retur: 'RTR-B02-261107-0001', dipotong: 17500, transaksi_tukar_id: baru.trx.id });

    const q = '?dari=2026-11-06T17:00:00Z&sampai=2026-11-07T17:00:00Z';
    const b = (await minta('GET', `/api/pusat/ringkasan${q}&cabang_id=${B.cabang.id}`, { token: tokenAdmin })).isi.per_cabang[0];
    assert.equal(b.penjualan_bersih, 5 * 17500 - 17500);
    assert.equal(b.tunai, 2 * 17500 + 35000, 'uang tunai yang benar-benar diterima');
    assert.equal(b.non_tunai, 0);
    assert.equal(b.total_retur, 17500);
  });

  test('riwayat di server juga tidak bisa diubah', async () => {
    await assert.rejects(db.pool.query("UPDATE transaksi SET total = 1"), /tidak boleh diubah/);
    await assert.rejects(db.pool.query('DELETE FROM mutasi_stok'), /tidak boleh dihapus/);
  });

  test('koreksi barang masuk: hanya berubah dari menunggu ke keputusan', async () => {
    const bm = { id: crypto.randomUUID(), cabang_id: A.cabang.id, supplier_id: A.supplier.id, no_faktur: 'F-1', status: 'terkirim', dibuat_oleh: A.kasir.id, dikirim_pada: '2026-11-05T02:30:00Z', created_at: '2026-11-05T02:20:00Z' };
    const bmi = { id: crypto.randomUUID(), barang_masuk_id: bm.id, barang_id: A.barang.id, jumlah: 40, hpp_satuan: 3100, harga_jual_baru: null, created_at: bm.created_at };
    const k = { id: crypto.randomUUID(), barang_masuk_item_id: bmi.id, jumlah_baru: 36, hpp_baru: null, alasan: 'Salah hitung', diminta_oleh: A.kasir.id, status: 'menunggu', diputuskan_oleh: null, diputuskan_pada: null, created_at: '2026-11-05T03:00:00Z' };
    const setuju = { ...k, status: 'disetujui', diputuskan_oleh: A.admin.id, diputuskan_pada: '2026-11-05T03:05:00Z' };
    const ubahLagi = { ...k, status: 'ditolak' };
    const draftLagi = { ...bm, no_faktur: 'F-UBAH', status: 'draft' };
    const r = await minta('POST', '/api/sinkron/kirim', {
      token: perangkat.A.token,
      isi: { item: [item('barang_masuk', bm), item('barang_masuk_item', bmi), item('koreksi_barang_masuk', k), item('koreksi_barang_masuk', setuju), item('koreksi_barang_masuk', ubahLagi), item('barang_masuk', draftLagi)] },
    });
    assert.deepEqual(r.isi.ditolak, []);
    const [[kk]] = await db.pool.query('SELECT status FROM koreksi_barang_masuk WHERE id = ?', [k.id]);
    assert.equal(kk.status, 'disetujui');
    const [[b]] = await db.pool.query('SELECT no_faktur, status FROM barang_masuk WHERE id = ?', [bm.id]);
    assert.deepEqual(b, { no_faktur: 'F-1', status: 'terkirim' }, 'barang masuk terkirim tetap terkunci');
  });

  test('perangkat yang dicabut tidak bisa sinkron lagi', async () => {
    const r = await minta('POST', `/api/pusat/perangkat/${perangkat.B.perangkat_id}/cabut`, { token: tokenAdmin });
    assert.equal(r.status, 200);
    const k = await minta('GET', '/api/sinkron/ambil?sejak=0', { token: perangkat.B.token });
    assert.equal(k.status, 401);
  });

  test('Admin pusat terkunci setelah 5 kali salah', async () => {
    const lain = await buatAdminPusat(db.pool, { namaPengguna: 'admin.kedua' });
    for (let i = 0; i < 4; i++) {
      assert.equal((await minta('POST', '/api/pusat/masuk', { isi: { nama_pengguna: lain.namaPengguna, sandi: 'salah-terus-1', kode: '123456' } })).status, 401);
    }
    assert.equal((await minta('POST', '/api/pusat/masuk', { isi: { nama_pengguna: lain.namaPengguna, sandi: 'salah-terus-1', kode: '123456' } })).status, 423);
    const benar = await minta('POST', '/api/pusat/masuk', { isi: { nama_pengguna: lain.namaPengguna, sandi: lain.sandi, kode: kodeTotp(lain.rahasia) } });
    assert.equal(benar.status, 423, 'sandi benar pun ditolak sampai dibuka');
  });

  test('isi bukan JSON dan alamat tidak dikenal', async () => {
    const r = await fetch(`${alamat}/api/pusat/masuk`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{rusak' });
    assert.equal(r.status, 400);
    assert.equal((await minta('GET', '/api/tidak-ada')).status, 404);
  });
  test('usulan harga kasir: Admin pusat menyetujui, harga sampai ke toko; keputusan kedua ditolak', async () => {
    const t = '2026-11-21T02:00:00Z';
    const usulan = (jumlahHarga, ekstra = {}) => ({
      id: crypto.randomUUID(), cabang_id: A.cabang.id, barang_id: A.barang.id, harga_lama: 17500, harga_baru: jumlahHarga,
      grosir_json: '[[10,14000]]', hpp: 16200, sumber: 'ubah_harga', ref_id: null, alasan: 'Promo', diminta_oleh: A.kasir.id,
      status: 'menunggu', diputuskan_oleh: null, diputuskan_di: null, diputuskan_pada: null, harga_jual_id: null, created_at: t, ...ekstra,
    });
    const u1 = usulan(15000);
    const u2 = usulan(16000);
    const kirim = await minta('POST', '/api/sinkron/kirim', { token: perangkat.A.token, isi: { item: [item('usulan_harga', u1), item('usulan_harga', u2)] } });
    assert.equal(kirim.isi.diterima.length, 2, JSON.stringify(kirim.isi));

    const tanpaToken = await minta('GET', '/api/pusat/usulan-harga?status=menunggu');
    assert.equal(tanpaToken.status, 401);
    const daftar = await minta('GET', '/api/pusat/usulan-harga?status=menunggu', { token: tokenAdmin });
    assert.equal(daftar.status, 200);
    const baris = daftar.isi.find((x) => x.id === u1.id);
    assert.equal(baris.barang_nama, 'Gula Pasir Premium 1 kg');
    assert.equal(baris.peminta_nama, 'Kasir Contoh');
    assert.equal(baris.turun_per_mil, 142, '17.500 → 15.000 turun 14,2% (dibulatkan ke bawah, sama dengan pos_core)');
    assert.deepEqual(baris.grosir, [{ min_qty: 10, harga: 14000 }]);

    const { kursor } = await ambil('A');
    const ok = await minta('POST', `/api/pusat/usulan-harga/${u1.id}/putuskan`, { token: tokenAdmin, isi: { setuju: true } });
    assert.equal(ok.status, 200, JSON.stringify(ok.isi));
    assert.equal(ok.isi.status, 'disetujui');
    const [[hj]] = await db.pool.query('SELECT * FROM harga_jual WHERE id = ?', [ok.isi.harga_jual_id]);
    assert.equal(hj.harga, 15000);
    assert.equal(hj.cabang_id, A.cabang.id);
    assert.equal(hj.dibuat_oleh, A.kasir.id);
    assert.equal(hj.disetujui_oleh, admin.id);
    const [[g]] = await db.pool.query('SELECT min_qty, harga FROM harga_grosir WHERE harga_jual_id = ?', [hj.id]);
    assert.deepEqual({ min_qty: g.min_qty, harga: g.harga }, { min_qty: 10, harga: 14000 });

    const p = await ambil('A', kursor);
    const tarik = p.perubahan.find((x) => x.tabel === 'usulan_harga' && x.baris.id === u1.id);
    assert.equal(tarik?.baris.status, 'disetujui', 'keputusan pusat sampai ke PC toko');
    assert.equal(tarik.baris.diputuskan_di, 'pusat');
    assert.equal(tarik.baris.harga_jual_id, hj.id);
    const urutHarga = p.perubahan.findIndex((x) => x.tabel === 'harga_jual' && x.baris.id === hj.id);
    assert.ok(urutHarga >= 0 && urutHarga < p.perubahan.indexOf(tarik), 'harga_jual datang sebelum usulan yang menunjuknya');

    const kedua = await minta('POST', `/api/pusat/usulan-harga/${u1.id}/putuskan`, { token: tokenAdmin, isi: { setuju: false } });
    assert.equal(kedua.status, 409);
    assert.match(kedua.isi.galat, /sudah disetujui/);

    // Toko lebih dulu memutuskan u2 → keputusan pusat ditolak dan keputusan toko tidak tertimpa.
    const diToko = { ...u2, status: 'ditolak', diputuskan_oleh: A.admin.id, diputuskan_di: 'toko', diputuskan_pada: '2026-11-21T03:00:00Z' };
    await minta('POST', '/api/sinkron/kirim', { token: perangkat.A.token, isi: { item: [item('usulan_harga', diToko)] } });
    const lambat = await minta('POST', `/api/pusat/usulan-harga/${u2.id}/putuskan`, { token: tokenAdmin, isi: { setuju: true } });
    assert.equal(lambat.status, 409);
    assert.match(lambat.isi.galat, /sudah ditolak.*di toko/);
    const [[x2]] = await db.pool.query('SELECT status, diputuskan_di FROM usulan_harga WHERE id = ?', [u2.id]);
    assert.deepEqual({ status: x2.status, diputuskan_di: x2.diputuskan_di }, { status: 'ditolak', diputuskan_di: 'toko' });

    const salahId = await minta('POST', '/api/pusat/usulan-harga/bukan-uuid/putuskan', { token: tokenAdmin, isi: { setuju: true } });
    assert.equal(salahId.status, 400);
    const tanpaPilihan = await minta('POST', `/api/pusat/usulan-harga/${u2.id}/putuskan`, { token: tokenAdmin, isi: {} });
    assert.equal(tanpaPilihan.status, 400);
  });
  test('ubah HPP dari pusat: hpp_barang baru sampai ke toko; HPP sama atau minus ditolak; barang di luar toko ditolak', async () => {
    const { kursor } = await ambil('A');
    const tanpaToken = await minta('POST', '/api/pusat/hpp', { isi: { cabang_id: A.cabang.id, barang_id: A.barang.id, hpp_baru: 16800 } });
    assert.equal(tanpaToken.status, 401);
    const sama = await minta('POST', '/api/pusat/hpp', { token: tokenAdmin, isi: { cabang_id: A.cabang.id, barang_id: A.barang.id, hpp_baru: A.hpp.hpp } });
    assert.equal(sama.status, 400);
    assert.match(sama.isi.galat, /sama dengan HPP sekarang/);
    const minus = await minta('POST', '/api/pusat/hpp', { token: tokenAdmin, isi: { cabang_id: A.cabang.id, barang_id: A.barang.id, hpp_baru: -1 } });
    assert.equal(minus.status, 400);
    const pecahan = await minta('POST', '/api/pusat/hpp', { token: tokenAdmin, isi: { cabang_id: A.cabang.id, barang_id: A.barang.id, hpp_baru: 16800.5 } });
    assert.equal(pecahan.status, 400);
    const bukanToko = await minta('POST', '/api/pusat/hpp', { token: tokenAdmin, isi: { cabang_id: crypto.randomUUID(), barang_id: A.barang.id, hpp_baru: 16800 } });
    assert.equal(bukanToko.status, 404);

    const ok = await minta('POST', '/api/pusat/hpp', { token: tokenAdmin, isi: { cabang_id: A.cabang.id, barang_id: A.barang.id, hpp_baru: 16800 } });
    assert.equal(ok.status, 201, JSON.stringify(ok.isi));
    assert.equal(ok.isi.hpp_lama, 16200);
    const [[h]] = await db.pool.query('SELECT * FROM hpp_barang WHERE id = ?', [ok.isi.id]);
    assert.equal(Number(h.hpp), 16800);
    assert.equal(h.ref_id, null);
    const [riwayat] = await db.pool.query('SELECT COUNT(*) AS n FROM hpp_barang WHERE cabang_id = ? AND barang_id = ?', [A.cabang.id, A.barang.id]);
    assert.equal(Number(riwayat[0].n), 2, 'riwayat HPP lama tetap ada');
    const stok = await minta('GET', `/api/pusat/stok?cabang_id=${A.cabang.id}`, { token: tokenAdmin });
    assert.equal(Number(stok.isi.find((x) => x.id === A.barang.id).hpp), 16800);

    const p = await ambil('A', kursor);
    const tarik = p.perubahan.find((x) => x.tabel === 'hpp_barang' && x.baris.id === ok.isi.id);
    assert.equal(Number(tarik?.baris.hpp), 16800, 'HPP dari pusat sampai ke PC toko');
    const [log] = await db.pool.query("SELECT aksi FROM log_aktivitas WHERE aksi = 'ubah_hpp'");
    assert.ok(log.length >= 1);
  });

  test('ubah harga + HPP sekaligus dari pusat: toko dipilih, satu transaksi, validasi, peringatan', async () => {
    const t = '2026-12-01T00:00:00Z';
    const barangId = crypto.randomUUID();
    await db.pool.query('INSERT INTO barang (id, barcode, nama, kategori_id, satuan, aktif, created_at, updated_at) VALUES (?, ?, ?, ?, ?, 1, ?, ?)', [barangId, '8990000009991', 'Teh Celup Contoh', A.kategori.id, 'pak', t, t]);
    for (const [toko, hppAwal] of [[A, 16000], [B, 16500]]) {
      await db.pool.query('INSERT INTO barang_cabang (cabang_id, barang_id, aktif, stok_minimum, created_at, updated_at) VALUES (?, ?, 1, 0, ?, ?)', [toko.cabang.id, barangId, t, t]);
      await db.pool.query('INSERT INTO hpp_barang (id, cabang_id, barang_id, hpp, ref_id, created_at) VALUES (?, ?, ?, ?, NULL, ?)', [crypto.randomUUID(), toko.cabang.id, barangId, hppAwal, t]);
    }
    await db.pool.query(
      "INSERT INTO harga_jual (id, barang_id, cabang_id, harga, sumber, ref_id, alasan, dibuat_oleh, disetujui_oleh, berlaku_mulai, created_at) VALUES (?, ?, NULL, 18000, 'pusat', NULL, '', ?, NULL, ?, ?)",
      [crypto.randomUUID(), barangId, admin.id, t, t],
    );
    const kirim = (isi) => minta('POST', '/api/pusat/harga-hpp', { token: tokenAdmin, isi: { barang_id: barangId, ...isi } });
    const hppDi = async (toko) => {
      const [[r]] = await db.pool.query('SELECT hpp FROM hpp_barang WHERE cabang_id = ? AND barang_id = ? ORDER BY created_at DESC LIMIT 1', [toko.cabang.id, barangId]);
      return Number(r.hpp);
    };
    const jumlah = async (tabel) => Number((await db.pool.query(`SELECT COUNT(*) AS n FROM ${tabel} WHERE barang_id = ?`, [barangId]))[0][0].n);

    assert.equal((await minta('POST', '/api/pusat/harga-hpp', { isi: { barang_id: barangId, hpp_baru: 1 } })).status, 401);
    const kosong = await kirim({});
    assert.equal(kosong.status, 400);
    assert.match(kosong.isi.galat, /harga jual atau HPP/);
    const tanpaToko = await kirim({ hpp_baru: 16500 });
    assert.equal(tanpaToko.status, 400);
    assert.match(tanpaToko.isi.galat, /Pilih toko/);
    const bukanToko = await kirim({ hpp_baru: 16500, cabang_ids: [crypto.randomUUID()] });
    assert.equal(bukanToko.status, 404);

    // Gagal di tengah (grosir di bawah HPP baru) → HPP tidak berubah sama sekali.
    const hppAwalA = await hppDi(A);
    const gagal = await kirim({ hpp_baru: 17000, cabang_ids: [A.cabang.id, B.cabang.id], harga: 19000, grosir: [{ min_qty: 10, harga: 16000 }], alasan: 'Promo' });
    assert.equal(gagal.status, 400, JSON.stringify(gagal.isi));
    assert.match(gagal.isi.galat, /Tingkat grosir 1/);
    assert.equal(await hppDi(A), hppAwalA);
    assert.equal(await hppDi(B), 16500);
    assert.equal(await jumlah('hpp_barang'), 2, 'tidak ada baris HPP baru');
    assert.equal(await jumlah('harga_jual'), 1, 'tidak ada baris harga baru');

    // Harga berubah tanpa alasan ditolak, HPP ikut batal.
    const tanpaAlasan = await kirim({ hpp_baru: 16100, cabang_ids: [A.cabang.id], harga: 20000 });
    assert.equal(tanpaAlasan.status, 400);
    assert.equal(await hppDi(A), 16000);

    // Berhasil: A berubah, B sudah 16500 → dilewati.
    const ok = await kirim({ hpp_baru: 16500, cabang_ids: [A.cabang.id, B.cabang.id], harga: 19000, grosir: [{ min_qty: 10, harga: 18000 }], alasan: 'Promo' });
    assert.equal(ok.status, 201, JSON.stringify(ok.isi));
    assert.equal(ok.isi.hpp_diubah.length, 1);
    assert.equal(ok.isi.hpp_diubah[0].cabang_id, A.cabang.id);
    assert.equal(ok.isi.hpp_diubah[0].hpp_lama, 16000);
    assert.deepEqual(ok.isi.hpp_dilewati, [B.cabang.id]);
    assert.equal(await hppDi(A), 16500);
    const [[hj]] = await db.pool.query('SELECT * FROM harga_jual WHERE id = ?', [ok.isi.harga_jual_id]);
    assert.equal(Number(hj.harga), 19000);
    assert.equal(hj.cabang_id, null);
    assert.equal(hj.alasan, 'Promo');
    const [[g]] = await db.pool.query('SELECT * FROM harga_grosir WHERE harga_jual_id = ?', [hj.id]);
    assert.deepEqual({ min_qty: Number(g.min_qty), harga: Number(g.harga) }, { min_qty: 10, harga: 18000 });

    // HPP saja: tidak butuh alasan; HPP di atas harga jual hanya peringatan; HPP sama di semua toko ditolak.
    const jeda = () => new Promise((r) => setTimeout(r, 1100)); // created_at hanya akurat sampai detik
    await jeda();
    const hargaSebelum = await jumlah('harga_jual');
    const hanyaHpp = await kirim({ hpp_baru: 19500, cabang_ids: [A.cabang.id, B.cabang.id] });
    assert.equal(hanyaHpp.status, 201, JSON.stringify(hanyaHpp.isi));
    assert.equal(hanyaHpp.isi.hpp_diubah.length, 2);
    assert.equal(hanyaHpp.isi.harga_jual_id, null);
    assert.match(hanyaHpp.isi.peringatan[0], /di atas harga jual/);
    assert.equal(await jumlah('harga_jual'), hargaSebelum);
    assert.equal(await hppDi(B), 19500);
    await jeda();
    const semuaSama = await kirim({ hpp_baru: 19500, cabang_ids: [A.cabang.id, B.cabang.id] });
    assert.equal(semuaSama.status, 400);
    assert.match(semuaSama.isi.galat, /sama dengan HPP sekarang/);

    // Harga saja tetap jalan seperti endpoint /harga.
    const hargaSaja = await kirim({ harga: 21000, alasan: 'Lainnya' });
    assert.equal(hargaSaja.status, 201, JSON.stringify(hargaSaja.isi));
    const [log] = await db.pool.query("SELECT aksi FROM log_aktivitas WHERE aksi IN ('ubah_hpp', 'ubah_harga_pusat')");
    assert.ok(log.length >= 4);
  });

  test('usulan HPP kasir: Admin pusat menyetujui, HPP sampai ke toko; keputusan kedua ditolak; toko lebih dulu menang', async () => {
    const t = '2026-12-18T02:00:00Z';
    const usulan = (hppBaru, ekstra = {}) => ({
      id: crypto.randomUUID(), cabang_id: A.cabang.id, barang_id: A.barang.id, hpp_lama: 16200, hpp_baru: hppBaru,
      diminta_oleh: A.kasir.id, status: 'menunggu', diputuskan_oleh: null, diputuskan_di: null, diputuskan_pada: null,
      hpp_barang_id: null, created_at: t, ...ekstra,
    });
    const u1 = usulan(16900);
    const u2 = usulan(17000);
    const kirim = await minta('POST', '/api/sinkron/kirim', { token: perangkat.A.token, isi: { item: [item('usulan_hpp', u1), item('usulan_hpp', u2)] } });
    assert.equal(kirim.isi.diterima.length, 2, JSON.stringify(kirim.isi));

    const daftar = await minta('GET', '/api/pusat/usulan-hpp?status=menunggu', { token: tokenAdmin });
    assert.equal(daftar.status, 200);
    const baris = daftar.isi.find((x) => x.id === u1.id);
    assert.equal(baris.barang_nama, 'Gula Pasir Premium 1 kg');
    assert.equal(baris.peminta_nama, 'Kasir Contoh');
    assert.ok(Number.isInteger(Number(baris.harga_eceran)) && Number(baris.harga_eceran) > 0, 'harga jual terkini ikut tampil');
    assert.equal((await minta('GET', '/api/pusat/usulan-hpp')).status, 401);

    const { kursor } = await ambil('A');
    const ok = await minta('POST', `/api/pusat/usulan-hpp/${u1.id}/putuskan`, { token: tokenAdmin, isi: { setuju: true } });
    assert.equal(ok.status, 200, JSON.stringify(ok.isi));
    assert.equal(ok.isi.status, 'disetujui');
    const [[h]] = await db.pool.query('SELECT * FROM hpp_barang WHERE id = ?', [ok.isi.hpp_barang_id]);
    assert.equal(Number(h.hpp), 16900);
    assert.equal(h.ref_id, u1.id);

    const p = await ambil('A', kursor);
    const tarik = p.perubahan.find((x) => x.tabel === 'usulan_hpp' && x.baris.id === u1.id);
    assert.equal(tarik?.baris.status, 'disetujui');
    assert.equal(tarik.baris.diputuskan_di, 'pusat');
    const urutHpp = p.perubahan.findIndex((x) => x.tabel === 'hpp_barang' && x.baris.id === h.id);
    assert.ok(urutHpp >= 0 && urutHpp < p.perubahan.indexOf(tarik), 'hpp_barang datang sebelum usulan yang menunjuknya');

    const kedua = await minta('POST', `/api/pusat/usulan-hpp/${u1.id}/putuskan`, { token: tokenAdmin, isi: { setuju: false } });
    assert.equal(kedua.status, 409);
    assert.match(kedua.isi.galat, /sudah disetujui/);

    const diToko = { ...u2, status: 'ditolak', diputuskan_oleh: A.admin.id, diputuskan_di: 'toko', diputuskan_pada: '2026-12-18T03:00:00Z' };
    await minta('POST', '/api/sinkron/kirim', { token: perangkat.A.token, isi: { item: [item('usulan_hpp', diToko)] } });
    const lambat = await minta('POST', `/api/pusat/usulan-hpp/${u2.id}/putuskan`, { token: tokenAdmin, isi: { setuju: true } });
    assert.equal(lambat.status, 409);
    assert.match(lambat.isi.galat, /sudah ditolak.*di toko/);
    const tanpaPilihan = await minta('POST', `/api/pusat/usulan-hpp/${u2.id}/putuskan`, { token: tokenAdmin, isi: {} });
    assert.equal(tanpaPilihan.status, 400);
    assert.equal((await minta('POST', '/api/pusat/usulan-hpp/bukan-uuid/putuskan', { token: tokenAdmin, isi: { setuju: true } })).status, 400);
  });

  test('barang masuk dari pusat: perintah sampai ke toko; isi dicek; status balik dari toko; setelah diterapkan tidak berubah', async () => {
    const { kursor } = await ambil('A');
    const isi = (ubah = {}) => ({
      cabang_id: A.cabang.id,
      supplier_nama: 'Toko Utama',
      no_faktur: 'SJ-001',
      item: [{ barang_id: A.barang.id, jumlah: 12, hpp: 16500, harga_jual: 18000, grosir: [{ min_qty: 10, harga: 17500 }] }],
      ...ubah,
    });
    assert.equal((await minta('POST', '/api/pusat/barang-masuk', { isi: isi() })).status, 401);
    const tanpaFaktur = await minta('POST', '/api/pusat/barang-masuk', { token: tokenAdmin, isi: isi({ no_faktur: ' ' }) });
    assert.equal(tanpaFaktur.status, 400);
    const kosong = await minta('POST', '/api/pusat/barang-masuk', { token: tokenAdmin, isi: isi({ item: [] }) });
    assert.equal(kosong.status, 400);
    const rugi = await minta('POST', '/api/pusat/barang-masuk', { token: tokenAdmin, isi: isi({ item: [{ barang_id: A.barang.id, jumlah: 1, hpp: 18000, harga_jual: 18000, grosir: [] }] }) });
    assert.equal(rugi.status, 400);
    assert.match(rugi.isi.galat, /lebih besar dari HPP/);
    const kembar = await minta('POST', '/api/pusat/barang-masuk', { token: tokenAdmin, isi: isi({ item: [isi().item[0], isi().item[0]] }) });
    assert.equal(kembar.status, 400);
    const bukanToko = await minta('POST', '/api/pusat/barang-masuk', { token: tokenAdmin, isi: isi({ cabang_id: crypto.randomUUID() }) });
    assert.equal(bukanToko.status, 404);

    const ok = await minta('POST', '/api/pusat/barang-masuk', { token: tokenAdmin, isi: isi() });
    assert.equal(ok.status, 201, JSON.stringify(ok.isi));
    const daftar = await minta('GET', '/api/pusat/barang-masuk?status=menunggu', { token: tokenAdmin });
    const baris = daftar.isi.find((x) => x.id === ok.isi.id);
    assert.equal(baris.status, 'menunggu');
    assert.equal(baris.item[0].nama, 'Gula Pasir Premium 1 kg');
    assert.equal(baris.item[0].jumlah, 12);

    const p = await ambil('A', kursor);
    const tarik = p.perubahan.find((x) => x.tabel === 'perintah_barang_masuk' && x.baris.id === ok.isi.id);
    assert.equal(tarik?.baris.status, 'menunggu', 'perintah sampai ke PC toko');

    // Toko A tidak boleh mengirim status untuk perintah milik toko lain.
    const curang = await minta('POST', '/api/sinkron/kirim', { token: perangkat.A.token, isi: { item: [item('perintah_barang_masuk', { ...tarik.baris, id: crypto.randomUUID(), cabang_id: B.cabang.id, status: 'diterapkan' })] } });
    assert.equal(curang.status, 200, JSON.stringify(curang.isi));
    assert.equal(curang.isi.diterima.length, 0);
    assert.match(curang.isi.ditolak[0].alasan, /bukan milik cabang/);

    // Toko A menerapkan, lalu melaporkan.
    const lapor = { ...tarik.baris, status: 'diterapkan', barang_masuk_id: crypto.randomUUID(), diterapkan_pada: '2026-12-22T10:00:00Z' };
    const kirim = await minta('POST', '/api/sinkron/kirim', { token: perangkat.A.token, isi: { item: [item('perintah_barang_masuk', lapor)] } });
    assert.equal(kirim.isi.diterima.length, 1, JSON.stringify(kirim.isi));
    const sesudah = (await minta('GET', '/api/pusat/barang-masuk', { token: tokenAdmin })).isi.find((x) => x.id === ok.isi.id);
    assert.equal(sesudah.status, 'diterapkan');
    // Status sudah final: laporan kedua tidak mengubahnya.
    await minta('POST', '/api/sinkron/kirim', { token: perangkat.A.token, isi: { item: [item('perintah_barang_masuk', { ...lapor, status: 'gagal', pesan: 'x' })] } });
    const akhir = (await minta('GET', '/api/pusat/barang-masuk', { token: tokenAdmin })).isi.find((x) => x.id === ok.isi.id);
    assert.equal(akhir.status, 'diterapkan');

    const stok = (await minta('GET', `/api/pusat/stok?cabang_id=${A.cabang.id}`, { token: tokenAdmin })).isi.find((x) => x.id === A.barang.id);
    assert.ok(Number(stok.harga_eceran) > 0 && Array.isArray(stok.grosir), 'stok pusat membawa harga eceran dan grosir untuk form');
    assert.equal((await minta('GET', '/api/pusat/supplier', { token: tokenAdmin })).status, 200);
  });

  test('pilih toko yang menjual barang: daftar semua toko, atur dijual/tidak, sampai ke PC toko', async () => {
    assert.equal((await minta('GET', `/api/pusat/barang-toko?barang_id=${A.barang.id}`)).status, 401);
    assert.equal((await minta('GET', '/api/pusat/barang-toko?barang_id=bukan-uuid', { token: tokenAdmin })).status, 400);
    assert.equal((await minta('GET', `/api/pusat/barang-toko?barang_id=${crypto.randomUUID()}`, { token: tokenAdmin })).status, 404);
    const awal = await minta('GET', `/api/pusat/barang-toko?barang_id=${A.barang.id}`, { token: tokenAdmin });
    assert.equal(awal.status, 200);
    const a = awal.isi.find((x) => x.cabang_id === A.cabang.id);
    assert.equal(Number(a.aktif), 1, 'toko A menjual barang ini');
    assert.ok(awal.isi.some((x) => x.cabang_id === B.cabang.id), 'semua toko tampil');

    const { kursor } = await ambil('A');
    const off = await minta('POST', '/api/pusat/barang-cabang', { token: tokenAdmin, isi: { cabang_id: A.cabang.id, barang_id: A.barang.id, aktif: 0 } });
    assert.equal(off.status, 200);
    const sesudah = await minta('GET', `/api/pusat/barang-toko?barang_id=${A.barang.id}`, { token: tokenAdmin });
    assert.equal(Number(sesudah.isi.find((x) => x.cabang_id === A.cabang.id).aktif), 0);
    const p = await ambil('A', kursor);
    assert.equal(Number(p.perubahan.find((x) => x.tabel === 'barang_cabang' && x.baris.barang_id === A.barang.id)?.baris.aktif), 0, 'PC toko menerima perubahan');
    await minta('POST', '/api/pusat/barang-cabang', { token: tokenAdmin, isi: { cabang_id: A.cabang.id, barang_id: A.barang.id, aktif: 1 } });
  });
});
