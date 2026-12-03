# Operasyon Runbook'u

🇬🇧 [English](RUNBOOK.md) | 🇹🇷 **Türkçe**

`shopdb` sunucusunda sık karşılaşılan durumlar için adım adım prosedürler.

**Varsayılan bağlantı:** Adımda aksi yazmıyorsa pgAdmin 4, kullanıcı `postgres`, veritabanı `shopdb`.

**Her prosedürde geçerli kurallar:**

1. Değiştirmeden önce bak. Önce salt okunur kontrolü çalıştır.
2. Geri alınabilir adımı tercih et (örneğin `DROP ROLE`'dan önce `NOLOGIN`).
3. Sonucu bir sorguyla doğrula.
4. Ne yaptığını ve ne zaman yaptığını yaz.
5. Parolayı asla bir SQL dosyasına, ekran görüntüsüne veya ticket'a yazma.

## İçindekiler

1. [Günlük sağlık kontrolü](#1-günlük-sağlık-kontrolü)
2. [Yeni kullanıcı ekleme](#2-yeni-kullanıcı-ekleme)
3. [Kullanıcının erişimini kaldırma](#3-kullanıcının-erişimini-kaldırma)
4. [Parola değiştirme](#4-parola-değiştirme)
5. [Kullanıcı "permission denied" alıyor](#5-kullanıcı-permission-denied-alıyor)
6. [Log'da çok sayıda başarısız giriş](#6-logda-çok-sayıda-başarısız-giriş)
7. [Uzun süren sorgu veya açık kalmış transaction](#7-uzun-süren-sorgu-veya-açık-kalmış-transaction)
8. [Ölü satırlar artmaya devam ediyor](#8-ölü-satırlar-artmaya-devam-ediyor)
9. [Yanlış sahiple oluşturulmuş tablo](#9-yanlış-sahiple-oluşturulmuş-tablo)

---

## 1. Günlük sağlık kontrolü

**Ne zaman:** Her iş günü.

[`sql/06_monitoring.sql`](../sql/tr/06_monitoring.sql) dosyasının her bölümünü ayrı çalıştır.

| Bölüm | Normal                                 | Normal değilse                                   |
| ----- | -------------------------------------- | ------------------------------------------------ |
| 1, 2  | Boyut yavaş değişiyor                  | Büyüyen tabloyu bul ve nedenini sor              |
| 3     | Yalnızca bilinen kullanıcı ve adresler | Bilinmeyen kullanıcı veya adres: prosedür 6      |
| 4     | Boş sonuç                              | Prosedür 7                                       |
| 5     | `last_autovacuum` yakın tarihli        | Prosedür 8                                       |
| 6     | Yoğun sistemde %99 civarı              | Eğilimi not et; düşmeye devam ederse incele      |

---

## 2. Yeni kullanıcı ekleme

**Ne zaman:** Yeni bir uygulamanın veya raporlama kullanıcısının erişime ihtiyacı var.

Kullanıcıyı bir grup rolüne ekle. Giriş yapan bir kullanıcıya asla doğrudan tablo yetkisi verme.

```sql
-- Salt okuma kullanıcısı: app_ro üyesi
CREATE ROLE new_report_user LOGIN IN ROLE app_ro;

-- Uygulama kullanıcısı: app_rw üyesi
-- CREATE ROLE new_app_user LOGIN IN ROLE app_rw;
```

Parolayı pgAdmin'de belirle: **Login/Group Roles → new_report_user → Properties → Definition → Password**.

**Doğrula:**

```sql
SELECT has_database_privilege('new_report_user', 'shopdb', 'CONNECT')     AS baglanabilir,
       has_schema_privilege('new_report_user', 'app', 'USAGE')             AS semayi_kullanir,
       has_table_privilege('new_report_user', 'app.orders', 'SELECT')      AS okuyabilir,
       has_table_privilege('new_report_user', 'app.orders', 'INSERT')      AS ekleyebilir;
```

Salt okuma kullanıcısı için beklenen: `true, true, true, false`.

---

## 3. Kullanıcının erişimini kaldırma

**Ne zaman:** Bir çalışan ayrıldığında veya bir uygulama kullanımdan kaldırıldığında.

**Adım 1: Yeni girişleri engelle.** `ALTER ROLE ... LOGIN` ile geri alınabilir.

```sql
ALTER ROLE report_user NOLOGIN;
```

**Adım 2: Kullanıcının açık oturumlarını kapat.** `NOLOGIN` zaten açık olan oturumları sonlandırmaz.

```sql
SELECT pg_terminate_backend(pid)
FROM pg_stat_activity
WHERE usename = 'report_user';
```

**Adım 3: Doğrula.**

```sql
SELECT rolname, rolcanlogin FROM pg_roles WHERE rolname = 'report_user';
-- Beklenen: rolcanlogin = false

SELECT count(*) FROM pg_stat_activity WHERE usename = 'report_user';
-- Beklenen: 0
```

**Adım 4 (sonra, onay alındıktan sonra): Rolü sil.**

```sql
REASSIGN OWNED BY report_user TO shop_owner;  -- sahip olduğu nesneleri devret
DROP OWNED BY report_user;                    -- kalan yetkilerini kaldır
DROP ROLE report_user;
```

`REASSIGN OWNED` ve `DROP OWNED` yalnızca o anki veritabanında çalışır. Rolün nesnesi veya yetkisi olan her veritabanında ayrıca çalıştır.

---

## 4. Parola değiştirme

**Ne zaman:** Planlı olarak veya bir parolanın sızmış olabileceği durumda.

1. Uygulama sahibiyle bir zaman belirle. Uygulama yeni parolayı aynı anda almalı.
2. pgAdmin'de: **Login/Group Roles → app_user → Properties → Definition → Password**. Yeni parolayı gir.
3. Uygulama yapılandırmasını güncelle ve bağlantılarını yeniden başlat.
4. Log'da doğrula: yeni girişlerde kullanıcı için `connection authenticated` görünmeli.

**Beklenecek durum:** Uygulama hâlâ eski parolayı kullanıyorsa, log'da uygulama sunucusunun adresinden tekrar eden `password authentication failed` satırları görünür. Bu bir saldırı değil, yapılandırma sorunudur (prosedür 6).

Parola yalnızca bağlanırken kontrol edilir. Zaten açık olan oturumlar parola değişince kapanmaz.

---

## 5. Kullanıcı "permission denied" alıyor

**Ne zaman:** Bir uygulama veya rapor yetki hatası alıyor.

PostgreSQL erişimi katman katman kontrol eder. `false` diyen ilk katmanı bul.

```sql
-- Kullanıcı ve tablo adını değiştir
SELECT has_database_privilege('app_user', 'shopdb', 'CONNECT')            AS k1_baglanti,
       has_schema_privilege('app_user', 'app', 'USAGE')                    AS k2_sema,
       has_table_privilege('app_user', 'app.orders', 'SELECT')             AS k3_select,
       has_table_privilege('app_user', 'app.orders', 'INSERT')             AS k3_insert,
       has_table_privilege('app_user', 'app.orders', 'UPDATE')             AS k3_update,
       has_table_privilege('app_user', 'app.orders', 'DELETE')             AS k3_delete;
```

```sql
-- Kullanıcı doğru grupta mı?
SELECT g.rolname AS grup_rolu
FROM pg_auth_members AS m
JOIN pg_roles AS u ON u.oid = m.member
JOIN pg_roles AS g ON g.oid = m.roleid
WHERE u.rolname = 'app_user';
```

| Bulgu                                   | Olası neden                                       | Çözüm                                        |
| --------------------------------------- | ------------------------------------------------- | -------------------------------------------- |
| Grup rolü yok                           | Kullanıcı `IN ROLE` olmadan oluşturulmuş           | `GRANT app_rw TO app_user;`                  |
| `k3_*` yalnızca yeni bir tabloda false  | Tabloyu `shop_owner` oluşturmamış                  | Prosedür 9                                   |
| `app_user` için `k3_delete` false       | **Tasarım gereği.** Uygulama siparişi silmez, iptal eder | Değişiklik yok; tasarımı açıkla        |
| Hata `must be owner` diyor              | `DROP`/`ALTER` sahiplik ister, yetki verilemez     | Değişikliği uygulama ile değil, `shop_owner` olarak yap |

Bir yetki hatasını, rolün ihtiyacından fazla yetki vererek çözme.

---

## 6. Log'da çok sayıda başarısız giriş

**Ne zaman:** Log'da çok sayıda `FATAL: password authentication failed` satırı var.

1. Docker Desktop'ta konteyner log'unu aç ve `password authentication failed` ara.
2. Her satırda `user=` ve `client=` değerlerini oku (`log_line_prefix` sayesinde yazıyor).
3. Karar ver:

| `client=` adresi               | Desen                                          | En olası neden                        | Yapılacak                                                |
| ------------------------------ | ---------------------------------------------- | ------------------------------------- | -------------------------------------------------------- |
| Bilinen uygulama sunucusu      | Aynı kullanıcı, düzenli aralıklarla            | Uygulamada eski parola kalmış         | Prosedür 4, adım 3                                       |
| Bilinmeyen adres               | Çok deneme, çoğu zaman farklı kullanıcı adları | Parola tahmini (brute force)          | Adresi `pg_hba.conf` veya güvenlik duvarında engelle; hedef alınan parolayı değiştir |

Bu laboratuvarda port yalnızca `127.0.0.1` üzerinde açık, bu yüzden başka makineler sunucuya ulaşamaz.

---

## 7. Uzun süren sorgu veya açık kalmış transaction

**Ne zaman:** Sağlık kontrolünün 4. bölümü satır döndürüyor.

**Adım 1: Bak.**

```sql
SELECT pid, usename, state,
       now() - xact_start AS transaction_suresi,
       pg_blocking_pids(pid) AS engelleyen,
       left(query, 60)       AS sorgu
FROM pg_stat_activity
WHERE datname = 'shopdb'
  AND state IN ('active', 'idle in transaction')
  AND pid <> pg_backend_pid()
ORDER BY xact_start;
```

**Adım 2: En küçük müdahaleyi seç.**

| State                   | Komut                       | Etkisi                                                       |
| ----------------------- | --------------------------- | ------------------------------------------------------------ |
| `active`                | `pg_cancel_backend(pid)`    | Çalışan sorguyu durdurur; oturum bağlı kalır                 |
| `idle in transaction`   | `pg_terminate_backend(pid)` | Oturumu kapatır; açık transaction geri alınır (ROLLBACK)     |

```sql
SELECT pg_cancel_backend(12345);     -- gerçek pid ile değiştir
SELECT pg_terminate_backend(12345);  -- yalnızca cancel yetmezse
```

`pg_cancel_backend` boştaki bir oturumda hiçbir şey yapmaz, çünkü durdurulacak çalışan bir sorgu yoktur. Transaction içindeki `active` bir sorgu cancel edilirse oturum `idle in transaction (aborted)` durumuna geçer; transaction yine bitmez.

**Adım 3:** Uygulama sahibine haber ver. `idle in transaction` genellikle bir kod hatasıdır (eksik `COMMIT` veya `ROLLBACK`).

**Önlem (bu laboratuvarda ayarlı değil):** `idle_in_transaction_session_timeout` bu tür oturumları otomatik kapatır.

---

## 8. Ölü satırlar artmaya devam ediyor

**Ne zaman:** 5. bölümde `n_dead_tup` yüksek ve `last_autovacuum` eski veya boş.

1. Önce prosedür 7'yi uygula. Uzun süre açık kalan bir transaction, VACUUM'un satırları temizlemesini engeller.
2. Tabloda elle VACUUM çalıştır, tek başına (`BEGIN` içinde değil):

```sql
VACUUM (VERBOSE) app.orders;
```

3. `Messages` sekmesinde `tuples: N removed` satırını kontrol et, sonra birkaç saniye bekleyip 5. bölümü tekrar çalıştır. `pg_stat` sayaçları gerçek zamanlı değildir.

Mesai saatinde **`VACUUM FULL` kullanma.** Tabloyu baştan yazar ve bitene kadar tüm okuma ve yazmalara kilitler.

---

## 9. Yanlış sahiple oluşturulmuş tablo

**Ne zaman:** Yeni bir tablo `report_user` veya `app_user` tarafından görülemiyor.

Varsayılan yetkiler yalnızca `shop_owner`'ın oluşturduğu tablolara uygulanır. `postgres`'in oluşturduğu bir tabloya otomatik yetki verilmez.

**Bul:**

```sql
SELECT tablename, tableowner
FROM pg_tables
WHERE schemaname = 'app'
  AND tableowner <> 'shop_owner';
-- Beklenen: satır yok
```

**Düzelt:** Varsayılan yetkiler sonradan uygulanmaz, bu yüzden yetkileri elle ver.

```sql
ALTER TABLE app.new_table OWNER TO shop_owner;
GRANT SELECT ON app.new_table TO app_ro;
GRANT SELECT, INSERT, UPDATE ON app.new_table TO app_rw;
```

Sahip değişince mevcut yetkiler kaybolmaz, yeni sahibin verdiği yetkilere dönüşür. Ama hiç yetki verilmemişse devredilecek bir şey de yoktur.

**Önlem:** Tabloları [`sql/02_schema.sql`](../sql/tr/02_schema.sql) dosyasındaki gibi `SET ROLE shop_owner;` sonrasında oluştur.
