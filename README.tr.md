# PostgreSQL Güvenli Yönetim

🇬🇧 [English](README.md) | 🇹🇷 **Türkçe**

Docker üzerinde bir PostgreSQL 18 sunucusu kurduğum ve junior DBA olarak yönettiğim uygulamalı bir laboratuvar projesi. Kapsadığı konular: roller, sahiplik, en az yetki ilkesi, kimlik doğrulama ve rutin kontroller.

> **Durum:** Tamamlandı. Roller, şema, örnek veri, en az yetki, kimlik doğrulama kontrolleri, loglama, izleme sorguları, operasyon runbook'u ve varlık-ilişki diyagramı hazır; 17 testin 17'si geçti.
>
> Bu kişisel bir laboratuvar projesidir, üretim ortamı deneyimi değildir. Tüm veriler yapaydır.
>
> **Dil notu:** Reponun ana dili İngilizcedir. [`sql/`](sql/) altındaki dosyaların açıklamaları İngilizce; Türkçe açıklamalı öğrenme kopyaları [`sql/tr/`](sql/tr/) klasöründe ve kodları birebir aynı. `evidence/` altındaki ekran görüntüleri daha önce alındığı için bazı sütun adları Türkçe (örneğin `olu_satir` = `dead_rows`). Örnek veri değerleri (isimler, şehirler, ürünler) bilerek Türkçe bırakıldı. PostgreSQL hata mesajları orijinal (İngilizce) haliyle duruyor.

> 📚 **Bu projeden öğrenmek mi istiyorsun?** [Ders Notları](docs/LEARNING_NOTES.tr.md) ile başla: ana noktalar, püf noktaları ve kontrol sorularıyla 11 ders.

## 1. Özet

| Alan             | Bu proje neyi gösteriyor                                                   |
| ---------------- | -------------------------------------------------------------------------- |
| Kurulum          | PostgreSQL 18, kalıcı depolamayla Docker'da çalışıyor.                     |
| Roller           | Grup rolleri ile giriş yapan kullanıcılar ayrılmış durumda.                |
| Sahiplik         | Tabloların sahibi giriş yapamayan bir rol.                                 |
| Veri bütünlüğü   | Primary key, foreign key, `CHECK`, `NOT NULL` ve `UNIQUE` kısıtları        |
| Erişim kontrolü  | En az yetki ve gelecekteki tablolar için varsayılan yetkiler               |
| Kimlik doğrulama | Parolalar SCRAM-SHA-256 ile saklanıyor; yanlış parola reddediliyor         |
| Loglama          | Girişler, başarısız girişler ve yetki hataları log'a yazılıyor             |
| İzleme           | Boyutlar, oturumlar, uzun transaction'lar, ölü satırlar, cache hit oranı   |
| Doğrulama        | Her adım SQL ile kontrol edildi ve sonuçlar kaydedildi.                    |

## 2. Mimari

```mermaid
flowchart LR
    A["Windows üzerinde pgAdmin 4"] -->|"127.0.0.1:5433"| B["Docker'da PostgreSQL 18"]
    B --> C[("Docker volume: pgdata")]
```

- PostgreSQL, Docker Compose ile çalışıyor.
- Veritabanı portu yalnızca `127.0.0.1` üzerinde açık; başka makinelerden erişilemez.
- Yönetici parolası GitHub'a gönderilmeyen yerel bir dosyadan okunuyor.

## 3. Veritabanı Tasarımı

**Veritabanı:** `shopdb` · **Şema:** `app` (sahibi `shop_owner`)

| Tablo             | Amaç             | Temel kurallar                                                                              |
| ----------------- | ---------------- | ------------------------------------------------------------------------------------------- |
| `app.customers`   | Müşteriler       | E-posta adresi benzersiz, ad zorunlu                                                        |
| `app.orders`      | Siparişler       | Var olan bir müşteriye bağlı olmalı; izin verilen durum değerleri; toplam tutar negatif olamaz |
| `app.order_items` | Sipariş satırları | Var olan bir siparişe bağlı olmalı; adet sıfırdan büyük olmalı; birim fiyat negatif olamaz |

### Varlık-İlişki Diyagramı (ERD)

```mermaid
erDiagram
    customers ||--o{ orders : "verir"
    orders ||--o{ order_items : "içerir"

    customers {
        bigint id PK "identity"
        text full_name "NOT NULL"
        text email UK "NOT NULL"
        text city
        timestamptz created_at "NOT NULL, varsayılan now()"
    }
    orders {
        bigint id PK "identity"
        bigint customer_id FK "NOT NULL"
        text status "pending, paid, shipped, cancelled"
        numeric total_amount "12,2; >= 0"
        timestamptz created_at "NOT NULL, varsayılan now()"
    }
    order_items {
        bigint id PK "identity"
        bigint order_id FK "NOT NULL"
        text product_name "NOT NULL"
        integer quantity "> 0"
        numeric unit_price "10,2; >= 0"
    }
```

- Bir müşterinin sıfır veya çok siparişi olabilir. Her sipariş tam olarak bir müşteriye aittir (`customer_id` `NOT NULL`).
- Bir siparişin sıfır veya çok satırı olabilir. Her satır tam olarak bir siparişe aittir (`order_id` `NOT NULL`).
- Şema, satırı olmayan bir siparişe izin verir. Diyagram iş isteklerini değil, veritabanının uyguladığı kuralları gösterir.

### Roller

| Rol           | Giriş yapabilir | Amaç                                          |
| ------------- | --------------- | --------------------------------------------- |
| `shop_owner`  | Hayır           | Şemanın ve tabloların sahibi                  |
| `app_rw`      | Hayır           | Uygulama için okuma-yazma grup rolü           |
| `app_ro`      | Hayır           | Salt okuma grup rolü                          |
| `app_user`    | Evet            | Uygulama kullanıcısı, `app_rw` üyesi          |
| `report_user` | Evet            | Raporlama kullanıcısı, `app_ro` üyesi         |

**Tabloların sahibi neden `shop_owner`:** PostgreSQL'de tablonun sahibi tabloyu silebilir veya değiştirebilir. Sahipliği uygulama kullanıcısından ayırmak, bir uygulama hatasının veya ele geçirilmiş bir hesabın verebileceği zararı azaltır.

## 4. Uygulama Adımları

| Adım | Dosya                                              | Açıklama                                                         |
| ---- | -------------------------------------------------- | ---------------------------------------------------------------- |
| 1    | [`compose.yaml`](compose.yaml)                     | PostgreSQL 18 konteyneri, kalıcı volume ve yalnızca yerel port   |
| 2    | [`sql/01_roles.sql`](sql/tr/01_roles.sql)             | Grup rolleri, giriş yapan kullanıcılar ve üyelikler              |
| 3    | [`sql/02_schema.sql`](sql/tr/02_schema.sql)           | `app` şeması ve sahibi `shop_owner` olan üç tablo                |
| 4    | [`sql/03_sample_data.sql`](sql/tr/03_sample_data.sql) | Tekrar üretilebilir yapay test verisi                            |
| 5    | [`sql/04_privileges.sql`](sql/tr/04_privileges.sql)   | En az yetki ve varsayılan yetkiler                               |
| 6    | [`sql/05_logging.sql`](sql/tr/05_logging.sql)         | Bağlantı loglama ve ayrıntılı log satırı ön eki                  |
| 7    | [`sql/06_monitoring.sql`](sql/tr/06_monitoring.sql)   | Salt okunur sağlık kontrolleri: boyutlar, oturumlar, ölü satırlar, cache |
| 8    | [`docs/RUNBOOK.tr.md`](docs/RUNBOOK.tr.md)         | Sık karşılaşılan dokuz operasyon durumu için adım adım prosedürler |

Giriş yapan kullanıcıların parolaları pgAdmin'de belirlenir ve bu repoda saklanmaz.

## 5. Testler ve Sonuçlar

| Kontrol                   | Beklenen sonuç                                          | Sonuç            | Kanıt                                          |
| ------------------------- | ------------------------------------------------------- | ---------------- | ---------------------------------------------- |
| Roller ve üyelikler       | Superuser yok; kullanıcılar doğru grupta                | Geçti            | [Ekran görüntüsü](evidence/01_roles.png)       |
| Şema ve tablo sahipliği   | Şema ve tabloların sahibi `shop_owner`                  | Geçti            | [Ekran görüntüsü](evidence/02_schema.png)      |
| Örnek veri                | 20 müşteri, 50 sipariş, 101 sipariş satırı              | Geçti            | [Ekran görüntüsü](evidence/03_sample_data.png) |
| Sipariş toplamları        | Toplamı yanlış sipariş sayısı: 0                        | Geçti            | [Ekran görüntüsü](evidence/03_sample_data.png) |
| Erişim kontrolü testleri  | İzinli işlemler yapılabiliyor, yasaklılar reddediliyor  | Geçti (12/12)    | [Test sonuçları](evidence/test_results.tr.md)  |
| Kimlik doğrulama testleri | Doğru parola kabul, yanlış parola ret                   | Geçti (2/2)      | [Test sonuçları](evidence/test_results.tr.md)  |
| Loglama testleri          | Giriş, yetki hatası ve başarısız giriş log'a yazılıyor  | Geçti (3/3)      | [Test sonuçları](evidence/test_results.tr.md)  |
| İzleme kontrolleri        | Altı salt okunur sağlık kontrolü çalıştırıldı           | Yapıldı          | [Operasyon kontrolleri](evidence/test_results.tr.md#operasyon-kontrolleri) |
| **Tüm testler**           |                                                         | **17/17**        | [Test sonuçları](evidence/test_results.tr.md)  |

### Sonraki adımlar

- [x] En az yetki ve varsayılan yetkileri tanımla
- [x] Her kullanıcı için izinli ve yasaklı işlemleri test et
- [x] SCRAM-SHA-256 kimlik doğrulamasını ve başarısız girişi doğrula
- [x] Bağlantı ve hata loglarını incele
- [x] İzleme sorgularını ve elle VACUUM kontrolünü ekle
- [x] Operasyon runbook'unu yaz
- [x] Varlık-ilişki diyagramı (ERD) ekle

## 6. Sınırlamalar

- Kişisel bilgisayarda tek sunuculu laboratuvar; yüksek erişilebilirlik veya replikasyon yok
- TLS yapılandırılmadı.
- Varsayılan Docker imajı, konteyner içindeki yerel bağlantılar için `trust` kullanıyor (pg_hba.conf satır 117–126). Konteynere erişimi olan biri parolasız bağlanabilir. pgAdmin bağlantıları satır 128'e uyar ve SCRAM-SHA-256 ister. Üretimde `trust` kuralları kaldırılırdı.
- Veri yapay ve küçük.

## 7. Nasıl Tekrar Kurulur

**Gereksinimler:** Docker Desktop ve pgAdmin 4

1. `secrets/postgres_password.txt` dosyasını oluştur ve tek satıra güçlü bir parola yaz.
2. `compose.yaml` içindeki `db` servisini başlat.
3. pgAdmin'de `127.0.0.1`, port `5433`, kullanıcı `postgres` ile bağlan.
4. [`sql/01_roles.sql`](sql/tr/01_roles.sql) dosyasını `postgres` veritabanında çalıştır.
5. `CREATE DATABASE shopdb;` komutunu tek başına çalıştır.
6. `shopdb`'ye bağlan, sonra [`sql/02_schema.sql`](sql/tr/02_schema.sql) ve [`sql/03_sample_data.sql`](sql/tr/03_sample_data.sql) dosyalarını çalıştır.
7. `shopdb` içinde [`sql/04_privileges.sql`](sql/tr/04_privileges.sql) dosyasını çalıştır.
8. `app_user` ve `report_user` parolalarını pgAdmin'de belirle.
9. [`sql/05_logging.sql`](sql/tr/05_logging.sql) içindeki her komutu ayrı çalıştır. `ALTER SYSTEM` bir transaction bloğu içinde çalışamaz.
10. `shopdb` içinde [`sql/06_monitoring.sql`](sql/tr/06_monitoring.sql) dosyasının her bölümünü ayrı çalıştır.

**`secrets/` klasörünü asla commit etme.**

## Kullanılan Teknolojiler

PostgreSQL 18 · Docker Compose · pgAdmin 4 · SQL
