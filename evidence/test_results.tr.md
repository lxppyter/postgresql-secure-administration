# Test Sonuçları

🇬🇧 [English](test_results.md) | 🇹🇷 **Türkçe**

**Ortam:** Docker'da PostgreSQL 18.7, testler pgAdmin 4'ten yapıldı
**Test tarihi:** 2026-12-02
**Yöntem:** Her test superuser ile değil, gerçek bir giriş kullanıcısıyla yapıldı.
Beklenen sonuçlar testlerden önce yazıldı.
Veriyi değiştirebilecek her test bir transaction içinde çalıştırıldı ve geri alındı (ROLLBACK).

PostgreSQL hata mesajları orijinal (İngilizce) haliyle bırakıldı.

## Özet

| Toplam | Geçti | Kaldı |
| ------ | ----- | ----- |
| 17     | 17    | 0     |

## Sonuçlar

| ID  | Kullanıcı   | Test                                                    | Beklenen                                                                          | Gerçekleşen                                               | Durum |
| --- | ----------- | ------------------------------------------------------- | --------------------------------------------------------------------------------- | --------------------------------------------------------- | ----- |
| T01 | report_user | app.orders'tan SELECT                                   | İzin var, 50 satır sayıldı                                                        | İzin var, 50 satır sayıldı                                | GEÇTİ |
| T02 | report_user | app.orders'tan DELETE                                   | Ret: permission denied for table orders                                           | Ret: permission denied for table orders                   | GEÇTİ |
| T03 | report_user | app.customers'a INSERT                                  | Ret: permission denied for table customers                                        | Ret: permission denied for table customers                | GEÇTİ |
| T04 | app_user    | app.customers'a INSERT                                  | İzin var                                                                          | İzin var, eklenen satır döndü; geri alındı                | GEÇTİ |
| T05 | app_user    | Sipariş durumunu 'cancelled' yapan UPDATE               | İzin var                                                                          | İzin var, durum cancelled döndü; geri alındı              | GEÇTİ |
| T06 | app_user    | app.orders'tan DELETE                                   | Ret: permission denied for table orders                                           | Ret: permission denied for table orders                   | GEÇTİ |
| T07 | app_user    | DROP TABLE app.order_items                              | Ret: must be owner of table order_items                                           | Ret: must be owner of table order_items                   | GEÇTİ |
| T08 | app_user    | TRUNCATE app.order_items                                | Ret: permission denied for table order_items                                      | Ret: permission denied for table order_items              | GEÇTİ |
| T09 | app_user    | app şemasında CREATE TABLE                              | Ret: permission denied for schema app                                             | Ret: permission denied for schema app                     | GEÇTİ |
| T10 | report_user | shop_owner'ın oluşturduğu yeni tablodan SELECT          | Varsayılan yetkilerle izin var                                                    | İzin var, count = 0                                       | GEÇTİ |
| T11 | report_user | Aynı yeni tabloya INSERT                                | Ret: permission denied for table privilege_test                                   | Ret: permission denied for table privilege_test           | GEÇTİ |
| T12 | app_user    | Sipariş durumunu geçersiz bir değerle ('canceled') UPDATE | Ret: violates check constraint orders_status_check                              | Ret: violates check constraint orders_status_check        | GEÇTİ |
| T13 | app_user    | pgAdmin'den doğru parolayla bağlanma                    | İzin var; system_user = scram-sha-256:app_user                                    | İzin var                                                  | GEÇTİ |
| T14 | app_user    | pgAdmin'den yanlış parolayla bağlanma                   | Ret: password authentication failed for user "app_user"                           | Ret                                                       | GEÇTİ |
| T15 | report_user | Başarılı giriş log'a yazılıyor                          | Log'da scram-sha-256 ile doğrulanan bağlantı ve pg_hba.conf satır 128 görünür     | Log'da: scram-sha-256 ile doğrulandı, satır 128           | GEÇTİ |
| T16 | report_user | Yetki hatası log'a yazılıyor                            | Log'da ERROR: permission denied for table orders ve hatalı komut görünür          | Log'da: ERROR ve hatalı komut                             | GEÇTİ |
| T17 | app_user    | Başarısız giriş log'a yazılıyor                         | Log'da FATAL: password authentication failed ve eşleşen pg_hba.conf satırı görünür | Log'da: FATAL, password authentication failed            | GEÇTİ |

## Notlar

- **T05:** İlk denemede yanlış yazılmış `canceled` değeri kullanıldı. CHECK kısıtı bunu reddetti ve hiçbir veri değişmedi. Test doğru değerle tekrarlandı. İlk sonuç T12 olarak kaydedildi.
- **T07:** `DROP TABLE` tablo sahipliği gerektirir. `GRANT` ile başka bir role verilemez.
- **T10–T11:** Geçici `app.privilege_test` tablosu `shop_owner` olarak oluşturuldu ve testlerden sonra silindi.
- **Loglama ayarı:** `ALTER SYSTEM` bir transaction bloğu içinde çalışamaz. pgAdmin'de script'in tamamını tek seferde çalıştırmak hata verdi (`08_run_all_queries_error.png`), bu yüzden komutlar tek tek çalıştırıldı.
- **Veri kontrolü:** Geri alınan testlerden sonra müşteri sayısı 20 olarak kaldı.

## Operasyon Kontrolleri

Bunlar [`sql/06_monitoring.sql`](../sql/tr/06_monitoring.sql) dosyasındaki salt okunur sağlık kontrolleridir. Sunucunun durumunu gösterirler; geçti/kaldı testi değildirler.

| Bölüm | Kontrol                        | Kaynak görünüm             | Neye bakılır                                                   | Kanıt                  |
| ----- | ------------------------------ | -------------------------- | -------------------------------------------------------------- | ---------------------- |
| 1     | Veritabanı boyutu              | `pg_database_size()`       | Beklenmeyen büyüme                                             | `09_database_size.png` |
| 2     | Tablo boyutları                | `pg_total_relation_size()` | En büyük tablolar, veri ve indeks boyutu                       | `09_table_sizes.png`   |
| 3     | Açık oturumlar                 | `pg_stat_activity`         | Kim, nereden, hangi durumda bağlı                              | `09_sessions.png`      |
| 4     | Uzun süren transaction'lar     | `pg_stat_activity`         | Boş sonuç; `idle in transaction` VACUUM temizliğini engeller   | `09_long_running.png`  |
| 5     | Ölü satırlar ve VACUUM         | `pg_stat_user_tables`      | `n_dead_tup` artarken `last_autovacuum` boş kalıyor mu         | `09_vacuum_stats.png`  |
| 6     | Cache hit oranı                | `pg_stat_database`         | Yoğun sistemde %99 civarı                                      | `09_cache_hit.png`     |

**VACUUM kontrolü:** `app.orders` için `last_autovacuum` doluydu; bu, autovacuum'un çalıştığını doğrular. Ayrıca elle `VACUUM (VERBOSE) app.orders` çalıştırıldı ve ardından `last_vacuum` doldu.

**İstatistik gecikmesi:** `pg_stat_*` görünümlerindeki sayaçlar gerçek zamanlı değildir. Her oturum sayaçlarını boşta kaldığında, en fazla saniyede bir, ortak belleğe gönderir. Değişiklikle aynı seferde çalıştırılan bir sorgu hâlâ eski değeri gösterir.

## Kanıtlar

Ekran görüntüleri bu klasördedir:

- `06_T01.png` – `06_T12.png`: erişim kontrolü testleri T01–T12
- `07_*.png`: kimlik doğrulama kontrolleri; `07_scram_connection.png` T13, `07_wrong_password.png` T14
- `08_settings_before.png`, `08_settings_after.png`: değişiklikten önce ve sonra loglama ayarları
- `08_log_successful_login.png`: T15
- `08_log_permission_denied.png`: T16
- `08_log_failed_login.png`: T17
- `08_run_all_queries_error.png`: Notlar'da açıklanan ALTER SYSTEM hatası
- `09_*.png`: operasyon kontrolleri; `09_vacuum_verbose.png` ve `09_dead_after_vacuum.png` `app.orders` tablosunun elle VACUUM edilmesini gösterir

**T15–T17 notu:** Loglama ayarları [`sql/05_logging.sql`](../sql/tr/05_logging.sql) dosyasındadır. Log Docker Desktop'ta okundu. Log saatleri UTC'dir.
