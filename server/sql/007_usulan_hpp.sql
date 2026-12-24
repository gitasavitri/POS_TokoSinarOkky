-- Migrasi 007 (18 Des 2026): ubah HPP tanpa barang masuk; usulan HPP dari kasir.
-- Sama dengan database/migrasi/007_usulan_hpp.sql di Aplikasi Toko.

CREATE TABLE usulan_hpp (
    id              CHAR(36)    NOT NULL PRIMARY KEY,
    cabang_id       CHAR(36)    NOT NULL,
    barang_id       CHAR(36)    NOT NULL,
    hpp_lama        BIGINT      NULL,
    hpp_baru        BIGINT      NOT NULL,
    diminta_oleh    CHAR(36)    NOT NULL,
    status          VARCHAR(10) NOT NULL,
    diputuskan_oleh CHAR(36)    NULL,
    diputuskan_di   VARCHAR(5)  NULL,
    diputuskan_pada VARCHAR(25) NULL,
    hpp_barang_id   CHAR(36)    NULL,
    created_at      VARCHAR(25) NOT NULL,
    KEY idx_usulan_hpp_status (cabang_id, status, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
