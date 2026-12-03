-- =====================================================================
-- 06_monitoring.sql
-- Amaç: Bir DBA'nın her gün baktığı temel sağlık kontrolleri.
--       Bu dosya hiçbir veriyi değiştirmez; yalnızca okur.
-- Çalıştırma yeri: shopdb veritabanı, postgres kullanıcısı.
-- Kullanım: Her bölümü ayrı seç ve çalıştır (F5).
--
-- Kaynaklar (PostgreSQL'in kendi istatistik görünümleri):
--   pg_stat_activity    -> şu an açık olan oturumlar
--   pg_stat_user_tables -> tablo başına satır ve VACUUM istatistikleri
--   pg_stat_database    -> veritabanı başına genel sayaçlar
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1) VERİTABANI BOYUTU
-- Disk dolmadan önce büyümeyi fark etmek için bakılır.
-- pg_size_pretty, bayt değerini "8 MB" gibi okunur hale getirir.
-- ---------------------------------------------------------------------
SELECT current_database()                                   AS veritabani,
       pg_size_pretty(pg_database_size(current_database())) AS boyut;


-- ---------------------------------------------------------------------
-- 2) TABLO BOYUTLARI
-- Bir tablonun diskteki toplam boyutu üç parçadan oluşur:
--   tablo verisi + indeksler + TOAST (büyük değerler için ayrı alan)
-- pg_total_relation_size hepsini toplar.
-- ---------------------------------------------------------------------
SELECT c.relname                                     AS tablo,
       pg_size_pretty(pg_relation_size(c.oid))       AS veri,
       pg_size_pretty(pg_indexes_size(c.oid))        AS indeksler,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS toplam
FROM pg_class AS c
JOIN pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname = 'app'
  AND c.relkind = 'r'                -- r = sıradan tablo
ORDER BY pg_total_relation_size(c.oid) DESC;


-- ---------------------------------------------------------------------
-- 3) AÇIK OTURUMLAR
-- Kim bağlı, nereden bağlı, şu an ne yapıyor?
-- state değerleri:
--   active              -> şu an sorgu çalıştırıyor
--   idle                -> bağlı ama boşta
--   idle in transaction -> transaction açık bırakılmış (dikkat!)
-- Not: Superuser olmayan biri başka kullanıcıların sorgu metnini göremez;
--      query sütununda <insufficient privilege> yazar.
-- regexp_replace, çok satırlı sorgu metnini tek satıra indirir.
-- ---------------------------------------------------------------------
SELECT pid,
       usename                    AS kullanici,
       application_name           AS uygulama,
       client_addr                AS istemci,
       state                      AS durum,
       now() - backend_start      AS oturum_suresi,
       left(regexp_replace(query, '\s+', ' ', 'g'), 60) AS son_sorgu
FROM pg_stat_activity
WHERE datname = 'shopdb'
ORDER BY backend_start;


-- ---------------------------------------------------------------------
-- 4) UZUN SÜREN SORGULAR VE AÇIK BIRAKILMIŞ TRANSACTION'LAR
-- 5 dakikadan uzun süren aktif sorguları ve uzun süredir
-- "idle in transaction" bekleyen oturumları listeler.
-- Açık bırakılan bir transaction, VACUUM'un eski satırları
-- temizlemesini engeller ve kilitleri tutmaya devam eder.
-- Normal durumda bu sorgu boş sonuç döndürür.
-- ---------------------------------------------------------------------
SELECT pid,
       usename                    AS kullanici,
       state                      AS durum,
       now() - xact_start         AS transaction_suresi,
       left(regexp_replace(query, '\s+', ' ', 'g'), 60) AS sorgu
FROM pg_stat_activity
WHERE datname = 'shopdb'
  AND state IN ('active', 'idle in transaction')
  AND xact_start < now() - interval '5 minutes'
ORDER BY xact_start;


-- ---------------------------------------------------------------------
-- 5) DEAD TUPLE VE VACUUM DURUMU
-- PostgreSQL'de UPDATE ve DELETE eski satırı hemen silmez.
-- Eski satır "dead tuple" olarak kalır (MVCC).
-- VACUUM bu alanı yeniden kullanılabilir yapar.
-- autovacuum bunu otomatik yapar; burada çalışıp çalışmadığını kontrol ederiz.
--   n_live_tup      -> yaşayan satır sayısı (tahmini)
--   n_dead_tup      -> temizlenmeyi bekleyen ölü satır sayısı
--   last_vacuum     -> elle çalıştırılan son VACUUM
--   last_autovacuum -> autovacuum'un son çalışması
-- ---------------------------------------------------------------------
SELECT relname                    AS tablo,
       n_live_tup                 AS canli_satir,
       n_dead_tup                 AS olu_satir,
       last_vacuum,
       last_autovacuum,
       last_analyze,
       last_autoanalyze
FROM pg_stat_user_tables
WHERE schemaname = 'app'
ORDER BY n_dead_tup DESC;


-- ---------------------------------------------------------------------
-- 6) CACHE HIT ORANI
-- Okunan blokların yüzde kaçı bellekten (shared_buffers) geldi?
--   blks_hit  -> bellekte bulundu
--   blks_read -> diskten (veya işletim sistemi önbelleğinden) okundu
-- Gerçek sistemlerde genellikle %99'un üstünde beklenir.
-- Küçük bir lab veritabanında sayı az olduğu için oran oynak olabilir.
-- ---------------------------------------------------------------------
SELECT datname                    AS veritabani,
       blks_hit,
       blks_read,
       round(100.0 * blks_hit / nullif(blks_hit + blks_read, 0), 2) AS cache_hit_yuzde
FROM pg_stat_database
WHERE datname = 'shopdb';