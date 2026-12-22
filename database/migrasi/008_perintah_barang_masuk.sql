-- ---------------------------------------------------------------------
-- Migrasi 008 (22 Des 2026): barang masuk yang dikirim dari Aplikasi Pusat ke toko ini.
-- Pusat hanya mengirim perintah (barang, jumlah, HPP masuk, harga). PC toko yang menerapkannya sebagai barang masuk biasa
-- (stok, HPP rata-rata tertimbang memakai stok toko ini sendiri, harga), lalu mengirim status balik ke pusat.
-- Status: menunggu -> diterapkan | gagal (pesan berisi alasan). Sudah diterapkan tidak bisa dibatalkan, hanya dikoreksi.
-- Baris tidak boleh dihapus; UPDATE hanya sekali: dari 'menunggu' ke hasil (trigger).
-- ---------------------------------------------------------------------

CREATE TABLE perintah_barang_masuk (
    id              TEXT PRIMARY KEY,
    cabang_id       TEXT NOT NULL REFERENCES cabang(id),
    supplier_nama   TEXT NOT NULL,
    no_faktur       TEXT NOT NULL,
    item_json       TEXT NOT NULL,                 -- [{barang_id, jumlah, hpp, harga_jual, grosir:[{min_qty,harga}]}]
    dibuat_oleh     TEXT NOT NULL REFERENCES pengguna(id),   -- Admin pusat
    status          TEXT NOT NULL DEFAULT 'menunggu' CHECK (status IN ('menunggu', 'diterapkan', 'gagal')),
    pesan           TEXT,
    barang_masuk_id TEXT REFERENCES barang_masuk(id),
    created_at      TEXT NOT NULL,
    diterapkan_pada TEXT
);

CREATE TRIGGER no_delete_perintah_barang_masuk BEFORE DELETE ON perintah_barang_masuk BEGIN SELECT RAISE(ABORT, 'perintah barang masuk tidak boleh dihapus'); END;

CREATE TRIGGER perintah_barang_masuk_final BEFORE UPDATE ON perintah_barang_masuk
WHEN OLD.status <> 'menunggu'
BEGIN SELECT RAISE(ABORT, 'perintah barang masuk sudah selesai'); END;

CREATE TRIGGER perintah_barang_masuk_hanya_hasil BEFORE UPDATE ON perintah_barang_masuk
WHEN OLD.status = 'menunggu' AND (
       NEW.id <> OLD.id OR NEW.cabang_id <> OLD.cabang_id OR NEW.supplier_nama <> OLD.supplier_nama OR NEW.no_faktur <> OLD.no_faktur
    OR NEW.item_json <> OLD.item_json OR NEW.dibuat_oleh <> OLD.dibuat_oleh OR NEW.created_at <> OLD.created_at
    OR NEW.status = 'menunggu')
BEGIN SELECT RAISE(ABORT, 'perintah barang masuk hanya boleh diubah untuk hasil'); END;
