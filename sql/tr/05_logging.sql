-- Türkçe açıklamalı öğrenme kopyası.
-- Kod, sql/05_logging.sql dosyasıyla aynıdır; yalnızca açıklamalar Türkçedir.
-- English version: sql/05_logging.sql

-- =====================================================================
-- 05_logging.sql
-- Amaç: Bağlantıları, bağlantı kapanışlarını ve log satırlarındaki
--       kullanıcı, veritabanı ve istemci bilgisini görünür yapmak.
-- Çalıştırma yeri: admin bağlantısı (superuser gerekir)
-- ÖNEMLİ: Her ALTER SYSTEM komutunu ayrı çalıştır.
--         Satırı seç ve yalnızca seçili kısmı çalıştır (F5).
-- =====================================================================

-- 1) Bağlantı girişimlerini, kimlik doğrulamayı ve yetkilendirmeyi logla.
--    PostgreSQL 18'de 'on', 'receipt,authentication,authorization' anlamına gelir.
ALTER SYSTEM SET log_connections = 'on';

-- 2) Bağlantı kapanınca kullanıcıyı ve oturum süresini logla.
ALTER SYSTEM SET log_disconnections = 'on';

-- 3) Her log satırına zaman, işlem numarası, kullanıcı, veritabanı ve istemci adresini ekle.
ALTER SYSTEM SET log_line_prefix = '%m [%p] user=%u db=%d client=%h ';

-- 4) Ayarları sunucuyu durdurmadan yeniden yükle.
SELECT pg_reload_conf();
