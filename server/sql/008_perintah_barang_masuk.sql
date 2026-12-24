-- Migrasi 008 (22 Des 2026): barang masuk yang dikirim dari Aplikasi Pusat ke satu toko.
-- Sama dengan database/migrasi/008_perintah_barang_masuk.sql di Aplikasi Toko.
-- PC toko yang menerapkannya (stok, HPP rata-rata memakai stok toko itu sendiri), lalu mengirim status balik.

CREATE TABLE perintah_barang_masuk (
    id              CHAR(36)     NOT NULL PRIMARY KEY,
    cabang_id       CHAR(36)     NOT NULL,
    supplier_nama   VARCHAR(120) NOT NULL,
    no_faktur       VARCHAR(80)  NOT NULL,
    item_json       MEDIUMTEXT   NOT NULL,
    dibuat_oleh     CHAR(36)     NOT NULL,
    status          VARCHAR(10)  NOT NULL,
    pesan           VARCHAR(300) NULL,
    barang_masuk_id CHAR(36)     NULL,
    created_at      VARCHAR(25)  NOT NULL,
    diterapkan_pada VARCHAR(25)  NULL,
    KEY idx_perintah_masuk_status (cabang_id, status, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
