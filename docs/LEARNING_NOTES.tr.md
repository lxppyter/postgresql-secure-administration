# Ders Notları

🇬🇧 [English](LEARNING_NOTES.md) | 🇹🇷 **Türkçe**

Bu notlar projeyi bir derse dönüştürür. Her derste öğrenilecek konular, kolayca gözden kaçan püf noktaları ve kendini kontrol etmen için birkaç soru var. Dersleri sırayla çalış; her biri bir öncekinin üstüne kurulur.

**Nasıl çalışılır:**

1. Dersin ana noktalarını oku.
2. Bağlantıdaki SQL dosyasını aç ve deneme amaçlı bir veritabanında çalıştır.
3. Kontrol sorularını, cevapları açmadan **önce** cevapla.
4. Bir hafta sonra geri dön ve soruları tekrar cevapla.

Bağlantılar, Türkçe açıklamalı SQL kopyalarına (`sql/tr/`) gider. PostgreSQL hata mesajları orijinal (İngilizce) haliyle yazılmıştır.

## İçindekiler

1. [Docker kurulumu](#1-docker-kurulumu)
2. [Roller ve kullanıcılar](#2-roller-ve-kullanıcılar)
3. [Sahiplik](#3-sahiplik)
4. [Şema ve kısıtlar](#4-şema-ve-kısıtlar)
5. [Yetkiler (en az yetki ilkesi)](#5-yetkiler-en-az-yetki-ilkesi)
6. [Erişim kontrolünü test etmek](#6-erişim-kontrolünü-test-etmek)
7. [Kimlik doğrulama](#7-kimlik-doğrulama)
8. [Loglama](#8-loglama)
9. [İzleme, MVCC ve VACUUM](#9-izleme-mvcc-ve-vacuum)
10. [Operasyon](#10-operasyon)
11. [Git ve güvenli yayınlama](#11-git-ve-güvenli-yayınlama)

---

## 1. Docker kurulumu

**Dosya:** [`compose.yaml`](../compose.yaml)

**Ana noktalar**

- **Adlandırılmış volume** (`pgdata`), konteyner silinip yeniden oluşturulsa bile veriyi korur.
- PostgreSQL 18 imajlarında volume `/var/lib/postgresql` yoluna bağlanır (eski rehberlerdeki `/var/lib/postgresql/data` değil).
- Port `127.0.0.1:5433:5432` olarak açılır. `127.0.0.1`, yalnızca bu bilgisayarın bağlanabileceği anlamına gelir. `5433` bilgisayardaki port, `5432` konteynerin içindeki porttur.
- Superuser parolası compose dosyasına yazılan bir ortam değişkeninden değil, bir **dosyadan** gelir (`POSTGRES_PASSWORD_FILE` + Docker secret).
- `pg_isready` kullanan `healthcheck`, sunucunun bağlantı kabul etmeye hazır olduğunu Docker'a bildirir.

**Püf noktaları**

- ⚠️ Konteyner başlarken secret dosyası yoksa Docker o isimde **boş bir klasör** oluşturur. Sunucu "superuser password is not specified" hatasıyla durur. Önce dosyayı oluştur.
- ⚠️ `POSTGRES_PASSWORD_FILE` yalnızca **veri klasörü boşken** (ilk başlatmada) okunur. Dosyayı sonradan değiştirmek parolayı değiştirmez.
- ⚠️ Portu `127.0.0.1` olmadan `5432:5432` diye açmak, veritabanını bütün ağa açar.

<details>
<summary>Kendini kontrol et</summary>

1. Konteyneri siliyorsun ama `pgdata` volume'unu tutuyorsun, sonra yeniden başlatıyorsun. Veri hâlâ orada mı?
   → Evet. Veri konteynerde değil, volume'da durur.
2. `secrets/postgres_password.txt` içindeki parolayı değiştirip konteyneri yeniden başlatıyorsun. `postgres` parolası değişir mi?
   → Hayır. Dosya yalnızca veri klasörü boşken, ilk başlatmada okunur.

</details>

---

## 2. Roller ve kullanıcılar

**Dosya:** [`sql/tr/01_roles.sql`](../sql/tr/01_roles.sql)

**Ana noktalar**

- PostgreSQL'de kullanıcı da grup da birer **rol**dür. "Kullanıcı", `LOGIN` özelliği olan bir roldür.
- **Grup rolleri** (`app_rw`, `app_ro`) `NOLOGIN`'dir ve yetkileri taşır. **Giriş yapan roller** (`app_user`, `report_user`) yetkiyi bir grubun üyesi olarak alır.
- `GRANT app_rw TO app_user`, `app_user`'ı üye yapar. Üye, varsayılan olarak grubun yetkilerini **miras alır**.
- `pg_auth_members` içindeki üyelik seçenekleri: `inherit_option` (yetkiler otomatik kullanılır), `set_option` (üye `SET ROLE` ile gruba geçebilir), `admin_option` (üye başkalarını ekleyebilir).
- Üç farklı "ben kimim?" fonksiyonu:
  - `session_user`: giriş yaptığın rol.
  - `current_user`: şu an yetkisi kontrol edilen rol (`SET ROLE` ile değişir).
  - `system_user` (PG16+): nasıl kimlik doğruladığın, örneğin `scram-sha-256:app_user`.

**Püf noktaları**

- ⚠️ Giriş yapan bir kullanıcıya asla doğrudan tablo yetkisi verme. İkinci bir kullanıcı geldiğinde her yetkiyi tekrar vermen gerekir ve denetim zorlaşır.
- ⚠️ psql'deki `\du` veya pgAdmin'deki rol listesi üyelikleri gösterir, tablo yetkilerini göstermez. Yetkileri `has_table_privilege()` ile kontrol et.

<details>
<summary>Kendini kontrol et</summary>

1. `app_user` giriş yapıp `SET ROLE app_rw;` çalıştırıyor. `session_user` ve `current_user` ne döndürür?
   → `session_user` = `app_user`, `current_user` = `app_rw`.
2. Yeni bir raporlama kullanıcısı geldi. En küçük doğru değişiklik nedir?
   → `CREATE ROLE new_user LOGIN IN ROLE app_ro;` ve parolayı pgAdmin'de belirlemek.

</details>

---

## 3. Sahiplik

**Dosya:** [`sql/tr/02_schema.sql`](../sql/tr/02_schema.sql)

**Ana noktalar**

- Bir tablonun **sahibi** onu `DROP` edebilir, `ALTER` edebilir ve üzerinde yetki verebilir. Bu sahip hakları `GRANT` ile başka bir role **verilemez**.
- Bu projede şemanın ve tabloların sahibi `shop_owner`, yani `NOLOGIN` bir rol. Uygulama kullanıcısı sahip değil, bu yüzden uygulamanın parolası çalınsa bile tablolar silinemez veya değiştirilemez.
- `CREATE SCHEMA app AUTHORIZATION shop_owner`, şemayı bu sahiple oluşturur.
- `CREATE TABLE`'dan önce `SET ROLE shop_owner`, yeni tabloların sahibini `shop_owner` yapar. `RESET ROLE` geri döner.

**Püf noktaları**

- ⚠️ Sahip olmayan biri `DROP TABLE` çalıştırınca `permission denied` değil `must be owner of table ...` hatası alır. Mesaj, eksik olanın bir yetki değil sahiplik olduğunu söyler.
- ⚠️ `SET ROLE`'u unutup tabloyu `postgres` olarak oluşturursan sahibi `postgres` olur ve varsayılan yetkiler uygulanmaz (bkz. ders 5).

<details>
<summary>Kendini kontrol et</summary>

1. `GRANT DROP ON app.orders TO app_rw` yazılabilir mi?
   → Hayır. DROP diye bir yetki yoktur; silmek sahiplik ister.
2. Tablo sahibinin `NOLOGIN` bir rol olması neden daha güvenli?
   → Kimse sahip olarak giriş yapamaz; giriş yapan rol (uygulama) da tabloları silemez veya değiştiremez.

</details>

---

## 4. Şema ve kısıtlar

**Dosyalar:** [`sql/tr/02_schema.sql`](../sql/tr/02_schema.sql), [`sql/tr/03_sample_data.sql`](../sql/tr/03_sample_data.sql)

**Ana noktalar**

- **Kısıtlar**, uygulamada hata olsa bile veriyi korur: `PRIMARY KEY`, `FOREIGN KEY` (`REFERENCES`), `UNIQUE`, `NOT NULL`, `CHECK`.
- `GENERATED ALWAYS AS IDENTITY`, `serial`'ın modern karşılığıdır. Satır ekleyen rollerin sequence yetkisine ihtiyacı **yoktur**.
- `numeric(12,2)` parayı tam olarak saklar; para için asla `float` kullanma.
- `generate_series`, yüzlerce `INSERT` satırı yazmadan tekrar üretilebilir test verisi oluşturur.
- `example.com` örnekler için ayrılmıştır; oradaki test e-postaları gerçek bir kişiye ulaşmaz.
- Bir **ERD** (bkz. README), iş isteklerini değil veritabanının uyguladığı kuralları göstermelidir. `NOT NULL` bir foreign key "tam olarak bir" demektir.

**Püf noktaları**

- ⚠️ Bir değerde yazım hatası (`'cancelled'` yerine `'canceled'`) `CHECK` kısıtı tarafından reddedilir. Bu, kısıtın işini yaptığını gösterir.
- ⚠️ Identity değerleri `ROLLBACK` ile geri **verilmez**. `id` değerlerinde boşluk olması normaldir.
- ⚠️ Şema, satırı olmayan bir siparişe izin verir. İş kuralı "en az bir satır" istiyorsa, basit bir kısıt bunu sağlayamaz.

<details>
<summary>Kendini kontrol et</summary>

1. `BEGIN; INSERT ...; ROLLBACK;` çalıştırıp sonra tekrar ekliyorsun. Yeni `id`, son kalıcı satırın bir fazlası mı olur?
   → Her zaman değil. Geri alınan ekleme bir identity değerini harcadı.
2. `customer_id bigint NOT NULL REFERENCES app.customers (id)` neyi garanti eder?
   → Her siparişin var olan tam olarak bir müşteriye ait olmasını.

</details>

---

## 5. Yetkiler (en az yetki ilkesi)

**Dosya:** [`sql/tr/04_privileges.sql`](../sql/tr/04_privileges.sql)

**Ana noktalar**

- **En az yetki:** her rol yalnızca işinin gerektirdiğini alır.
- Bir rolün tabloya ulaşması için **üç katmanda** izni olmalı. Kontrol bu sırayla yapılır:
  1. Veritabanı: `CONNECT`
  2. Şema: `USAGE`
  3. Tablo: `SELECT`, `INSERT`, `UPDATE`, `DELETE`, ...
- `PUBLIC` bütün roller demektir. Varsayılan olarak her rol yeni bir veritabanına `CONNECT` olabilir ve `TEMPORARY` tablo oluşturabilir. `REVOKE ALL ON DATABASE shopdb FROM PUBLIC` bunu kaldırır.
- `GRANT ... ON ALL TABLES IN SCHEMA` yalnızca **şu an var olan** tablolara uygulanır.
- `ALTER DEFAULT PRIVILEGES FOR ROLE shop_owner IN SCHEMA app`, `shop_owner`'ın **gelecekte oluşturacağı** tablolara uygulanır.
- Uygulamaya `DELETE` verilmez: siparişler silinmez, iptal edilir; böylece geçmiş korunur.
- Yetkiyi tahmin etme, fonksiyonlarla kontrol et: `has_database_privilege`, `has_schema_privilege`, `has_table_privilege`.

**Püf noktaları**

- ⚠️ Varsayılan yetkiler **yalnızca oluşturma anında** ve **yalnızca `FOR ROLE` ile belirtilen rol için** çalışır. `postgres`'in oluşturduğu tablo hiçbir şey almaz. Sahibini sonradan değiştirmek de kuralı tetiklemez; yetkiyi elle ver.
- ⚠️ Tablonun sahibi değişince mevcut yetkiler korunur (yeni sahibin verdiği yetkilere dönüşür). Hiç yetki yoksa devredilecek bir şey de yoktur.
- ⚠️ `ALTER DEFAULT PRIVILEGES` içinde nesne tipi çoğuldur (`ON TABLES`); `GRANT ... ON TABLE app.x` tek bir tablo içindir.
- ⚠️ Bir yetki hatasını, rolün ihtiyacından fazla yetki vererek çözme.

<details>
<summary>Kendini kontrol et</summary>

1. `postgres`, `app.coupons` tablosunu oluşturuyor, sonra yalnızca `ALTER TABLE app.coupons OWNER TO shop_owner;` çalıştırıyor. `report_user` tabloyu okuyabilir mi?
   → Hayır. Tabloda hiç yetki yoktu ve sahip değişince varsayılan yetkiler uygulanmaz.
2. Bir kullanıcının tabloda `SELECT` yetkisi var ama `permission denied for schema app` alıyor. Eksik olan ne?
   → Şemada `USAGE`.

</details>

---

## 6. Erişim kontrolünü test etmek

**Dosya:** [`evidence/test_results.tr.md`](../evidence/test_results.tr.md)

**Ana noktalar**

- Testi asla superuser ile değil, **gerçek giriş kullanıcılarıyla** yap. Superuser her yetki kontrolünü geçer, test hiçbir şey kanıtlamaz.
- **Beklenen sonucu testten önce** yaz.
- **Negatif testler** ekle: reddedilmesi gereken işlemler. Güvenlik hatalarının çoğu, başarısız olması gerekirken başarılı olan şeylerdir.
- Veriyi değiştiren her testi `BEGIN; ... ROLLBACK;` içinde çalıştır.
- Hata mesajını aynen kaydet. `permission denied`, `must be owner` ve `violates check constraint` üç farklı nedeni gösterir.

**Püf noktaları**

- ⚠️ Beklenen sonucu yazılmamış bir test başarısız olamaz; her sonucu "tamam" diye okursun.
- ⚠️ Ekran görüntüsünü testi çalıştırdığın anda al. Sonradan her şeyi yeniden çalıştırmak zaman kaybettirir.

<details>
<summary>Kendini kontrol et</summary>

1. `app_user`'ın yetkilerini `postgres` ile test etmek neden işe yaramaz?
   → Superuser yetki kontrollerini atlar.
2. `app_user`, `TRUNCATE app.order_items` çalıştırıyor. Ne beklersin ve neden?
   → Ret (`permission denied`), çünkü `TRUNCATE` verilmedi.

</details>

---

## 7. Kimlik doğrulama

**Ana noktalar**

- `pg_hba.conf` kuralları **yukarıdan aşağı** okunur; **ilk eşleşen satır** yöntemi belirler. Sonraki satırlara geçilmez.
- `trust` parolasız demektir. Resmî Docker imajı, konteyner içindeki bağlantılar için `trust`, diğerleri için `scram-sha-256` kullanır (`host all all all scram-sha-256`).
- Windows'taki pgAdmin bağlantıları Docker ağ geçidinden gelir (örneğin `172.18.0.1`), bu yüzden `scram-sha-256` satırına uyar.
- **SCRAM-SHA-256** ile **md5** farkı: md5'te çalınan hash ile doğrudan giriş yapılabilir (pass-the-hash). SCRAM verifier ile giriş yapılamaz. Zayıf parolalar ise çalınan verifier'dan çevrimdışı tahminle yine kırılabilir.
- `password_encryption = scram-sha-256`, yeni parolaların nasıl saklanacağını belirler.
- `system_user` kullanılan yöntemi gösterir: `scram-sha-256:app_user`.

**Püf noktaları**

- ⚠️ `pg_authid.rolpassword` verifier'ı tutar. Değerin tamamını asla ekrana getirme; `left(rolpassword, 14)` yalnızca yöntemi gösterir.
- ⚠️ Parolayı bir SQL dosyasında `ALTER ROLE ... PASSWORD '...'` ile vermek, parolayı dosyaya yazmak demektir. Parolaları pgAdmin penceresinden ver.
- ⚠️ Parola **yalnızca bağlantı açılırken** kontrol edilir. Değiştirmek, zaten açık olan oturumları kapatmaz.

<details>
<summary>Kendini kontrol et</summary>

1. pg_hba.conf'ta 100. satırda `host all all 0.0.0.0/0 trust`, 128. satırda `host all all all scram-sha-256` var. Uzak bir istemci bağlanıyor. Hangi yöntem kullanılır?
   → `trust` (önce 100. satır eşleşir).
2. Sızan bir SCRAM verifier neden sızan bir md5 hash'inden daha az tehlikelidir?
   → SCRAM verifier ile doğrudan giriş yapılamaz; md5 hash'i ile yapılabilir.

</details>

---

## 8. Loglama

**Dosya:** [`sql/tr/05_logging.sql`](../sql/tr/05_logging.sql)

**Ana noktalar**

- `ALTER SYSTEM`, ayarları `postgresql.conf`'u geçersiz kılan `postgresql.auto.conf` dosyasına yazar.
- `pg_reload_conf()`, `pg_settings` içinde `context` değeri `sighup` olan ayarları uygular. Context değeri `superuser-backend` olanlar (örneğin `log_connections`) reload'dan sonra açılan yeni oturumlarda geçerli olur. `postmaster` olanlar yeniden başlatma ister; `pending_restart` bunları gösterir.
- PostgreSQL 18: `log_connections = 'on'`, `receipt,authentication,authorization` anlamına gelir.
- `log_line_prefix = '%m [%p] user=%u db=%d client=%h '` her satıra zaman, işlem numarası, kullanıcı, veritabanı ve istemci adresini ekler. Bu olmadan log satırı **kimin** ve **nereden** geldiğini söylemez.
- Log'da nelere bakılır:
  - Başarılı giriş: `connection authenticated ... method=scram-sha-256 ... line 128`
  - Başarısız giriş: `FATAL: password authentication failed for user ...`
  - Yetki hatası: `ERROR: permission denied for table ...` ve ardından `STATEMENT: ...`

**Püf noktaları**

- ⚠️ `ALTER SYSTEM` bir transaction bloğu içinde çalışamaz. pgAdmin, birden fazla komut içeren bir seçimi tek transaction olarak gönderir; bu yüzden her komutu ayrı çalıştır.
- ⚠️ `log_statement = 'all'` kullanma: `ALTER ROLE ... PASSWORD` dahil her komutu log'a yazar.
- ⚠️ **Başarısız** bir komut tam metniyle log'a yazılır (`STATEMENT:` satırı). Başarısız bir `ALTER ROLE ... PASSWORD` parolayı log'a sızdırır.
- ⚠️ Docker Desktop log saatlerini UTC olarak gösterir (Türkiye UTC+3).

<details>
<summary>Kendini kontrol et</summary>

1. `log_line_prefix`'i değiştirip `SELECT pg_reload_conf();` çalıştırıyorsun. Yeniden başlatma gerekir mi?
   → Hayır. Context değeri `sighup`.
2. Log'da `app_user` için 300 başarısız giriş var; her 10 saniyede bir, uygulama sunucusunun adresinden, parola değişikliğinden bir gün sonra. En olası neden?
   → Uygulama yeni bağlantılar için hâlâ eski parolayı kullanıyor.

</details>

---

## 9. İzleme, MVCC ve VACUUM

**Dosya:** [`sql/tr/06_monitoring.sql`](../sql/tr/06_monitoring.sql)

**Ana noktalar**

- Temel görünümler: `pg_stat_activity` (oturumlar), `pg_stat_user_tables` (satırlar ve VACUUM geçmişi), `pg_stat_database` (veritabanı sayaçları).
- **MVCC:** `UPDATE` satırın yeni bir sürümünü yazar; `DELETE` satırı işaretler. Eski sürümler, onları hâlâ okuyabilecek transaction'lar için kalır. Artık kimsenin göremediği sürümler **dead tuple** (ölü satır) olur.
- **Geri alınan** bir `UPDATE` da ölü satır bırakır: yeni sürümler çoktan yazılmıştı.
- **VACUUM**, ölü satırların alanını yeniden kullanılabilir yapar. **autovacuum**, ölü satırlar `autovacuum_vacuum_threshold + autovacuum_vacuum_scale_factor × satır sayısı` değerini geçince çalışır (varsayılan 50 + %20).
- Oturum durumları: `active`, `idle`, `idle in transaction`, `idle in transaction (aborted)`.
- `pg_cancel_backend(pid)` çalışan **sorguyu** durdurur; `pg_terminate_backend(pid)` **oturumu** kapatır ve transaction'ını geri alır.

**Püf noktaları**

- ⚠️ `pg_stat_*` sayaçları **gerçek zamanlı değildir**. Oturum sayaçlarını boşta kaldığında, en fazla saniyede bir gönderir. Değişiklikle aynı seferde çalıştırılan sorgu eski değeri gösterir. `VACUUM (VERBOSE)` çıktısı ise kesindir.
- ⚠️ `idle in transaction` bir oturum, hâlâ görebileceği satırları VACUUM'un silmesini engeller ve kilitlerini tutar.
- ⚠️ `pg_cancel_backend`, `idle in transaction` oturumda hiçbir şey yapmaz: çalışan bir sorgu yoktur.
- ⚠️ `VACUUM` bir transaction bloğu içinde çalışamaz.
- ⚠️ `VACUUM FULL` tabloyu baştan yazar ve okuma/yazmaya kilitler; mesai saatinde kullanma.

<details>
<summary>Kendini kontrol et</summary>

1. `orders` tablosunda 50 satır var. `BEGIN; UPDATE app.orders SET status = status; ROLLBACK;` çalıştırıyorsun. Kaç ölü satır oluşur?
   → 50.
2. Bir oturum 20 dakikadır `idle in transaction`. Ona `pg_cancel_backend` uyguluyorsun. Sonra durumu ne olur?
   → Hâlâ `idle in transaction`.

</details>

---

## 10. Operasyon

**Dosya:** [`docs/RUNBOOK.tr.md`](RUNBOOK.tr.md)

**Ana noktalar**

- Runbook, "şu olursa şu adımları uygula" belgesidir. Gece 3'te okunur; adımlar kısa ve sıralı olmalıdır.
- Kurallar: değiştirmeden önce bak; geri alınabilir adımı seç; sonucu bir sorguyla doğrula; ne yaptığını yaz; parolayı hiçbir yere yazma.
- **Erişim kaldırma sırası:** `ALTER ROLE ... NOLOGIN` → açık oturumları kapat → doğrula → sonra, onaydan sonra: `REASSIGN OWNED`, `DROP OWNED`, `DROP ROLE`.
- **Parola değişikliği**, uygulamanın da aynı anda yeni parolaya geçmesini gerektirir.

**Püf noktaları**

- ⚠️ `NOLOGIN` yalnızca **yeni** bağlantıları engeller. Açık oturumlar sen kapatana kadar çalışmaya devam eder.
- ⚠️ `REASSIGN OWNED` ve `DROP OWNED` yalnızca **o anki veritabanında** çalışır. Rolün nesnesi veya yetkisi olan her veritabanında ayrıca çalıştır.

<details>
<summary>Kendini kontrol et</summary>

1. Neden `DROP ROLE` yerine önce `NOLOGIN`?
   → Geri alınabilir ve hemen etki eder; `DROP ROLE` kalıcıdır ve rolün hâlâ nesnesi veya yetkisi varsa hata verir.

</details>

---

## 11. Git ve güvenli yayınlama

**Ana noktalar**

- Küçük commit'ler: her biri tek bir konu, açık bir özet ve açıklamayla.
- `.gitignore`, `secrets/`, `.env`, dump ve yedek dosyalarını baştan Git'in dışında tutar.
- `* text=auto eol=lf` içeren `.gitattributes`, Windows/Linux satır sonu farklarının yarattığı gürültüyü önler.
- Bir repo public olmadan önce yalnızca bugünkü dosyalar değil, **tüm geçmiş** taranır.

**Püf noktaları**

- ⚠️ Bir sırrı yeni bir commit'le silmek onu geçmişten silmez. Sızan bir sır önce **değiştirilir**, sonra geçmiş yeniden yazılır. Sızan bir sır geri alınamaz, yalnızca geçersiz kılınabilir.
- ⚠️ Ekran görüntüleri de sır sızdırabilir. Commit'ten önce kontrol et.

<details>
<summary>Kendini kontrol et</summary>

1. Bir parola dosyası 3. commit'e girdi ve 5. commit'te silindi. Repoyu public yapmak güvenli mi?
   → Hayır. Dosya 3. commit'te hâlâ duruyor. Parolayı değiştir, sonra geçmişi yeniden yaz.

</details>
