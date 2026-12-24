-- ---------------------------------------------------------------------
-- Migrasi 007 (18 Des 2026): ubah HPP tanpa barang masuk.
-- SPV/Admin: langsung berlaku = baris BARU di hpp_barang (riwayat tidak diubah, ref_id NULL).
-- Kasir: usulan HPP berstatus 'menunggu'; HPP lama tetap berlaku sampai SPV/Admin menyetujui.
-- Disetujui -> baris baru di hpp_barang (ref_id = id usulan). Ditolak -> tidak ada perubahan.
-- Yang memutuskan lebih dulu yang berlaku (SPV/Admin di toko atau Admin di pusat); keputusan kedua ditolak.
-- Stok tidak berubah. Laba transaksi lama tidak berubah (transaksi_item menyimpan hpp_satuan saat dijual).
-- Baris tidak boleh dihapus; UPDATE hanya sekali: dari 'menunggu' ke keputusan (trigger).
-- ---------------------------------------------------------------------

CREATE TABLE usulan_hpp (
    id              TEXT PRIMARY KEY,
    cabang_id       TEXT NOT NULL REFERENCES cabang(id),
    barang_id       TEXT NOT NULL REFERENCES barang(id),
    hpp_lama        INTEGER CHECK (hpp_lama >= 0),          -- HPP saat usulan dibuat (NULL kalau belum punya HPP)
    hpp_baru        INTEGER NOT NULL CHECK (hpp_baru >= 0),
    diminta_oleh    TEXT NOT NULL REFERENCES pengguna(id),
    status          TEXT NOT NULL DEFAULT 'menunggu'
                        CHECK (status IN ('menunggu', 'disetujui', 'ditolak')),
    diputuskan_oleh TEXT REFERENCES pengguna(id),           -- NULL kalau diputuskan dari Aplikasi Pusat
    diputuskan_di   TEXT CHECK (diputuskan_di IN ('toko', 'pusat')),
    diputuskan_pada TEXT,
    hpp_barang_id   TEXT REFERENCES hpp_barang(id),         -- baris HPP yang ditulis saat disetujui
    created_at      TEXT NOT NULL
);
CREATE INDEX idx_usulan_hpp_status ON usulan_hpp(cabang_id, status, created_at);

CREATE TRIGGER no_delete_usulan_hpp BEFORE DELETE ON usulan_hpp BEGIN SELECT RAISE(ABORT, 'usulan_hpp tidak boleh dihapus'); END;

-- Usulan yang sudah diputuskan tidak boleh diubah lagi.
CREATE TRIGGER usulan_hpp_final BEFORE UPDATE ON usulan_hpp
WHEN OLD.status <> 'menunggu'
BEGIN SELECT RAISE(ABORT, 'usulan HPP sudah diputuskan'); END;

-- Saat diputuskan, hanya kolom keputusan yang boleh berubah.
CREATE TRIGGER usulan_hpp_hanya_keputusan BEFORE UPDATE ON usulan_hpp
WHEN OLD.status = 'menunggu' AND (
       NEW.id <> OLD.id OR NEW.cabang_id <> OLD.cabang_id OR NEW.barang_id <> OLD.barang_id
    OR NEW.hpp_baru <> OLD.hpp_baru OR NEW.diminta_oleh <> OLD.diminta_oleh OR NEW.created_at <> OLD.created_at
    OR NEW.status = 'menunggu')
BEGIN SELECT RAISE(ABORT, 'usulan HPP hanya boleh diubah untuk keputusan'); END;
