-- Türkçe açıklamalı öğrenme kopyası.
-- Kod, sql/02_schema.sql dosyasıyla aynıdır; yalnızca açıklamalar Türkçedir.
-- English version: sql/02_schema.sql

-- Şema oluşturuyoruz. Sahibi shop_owner.
CREATE SCHEMA app AUTHORIZATION shop_owner;

-- shop_owner rolüne geçiyoruz
SET ROLE shop_owner;

-- Tabloları shop_owner olarak oluşturuyoruz.

-- PostgreSQL'de bir tablonun sahibi o tabloyu silebilir ve yapısını değiştirebilir. 
-- Uygulama kullanıcısı sahip olursa bir hata veya saldırı tabloyu silebilir. 
-- Bu yüzden tabloları giriş yapamayan shop_owner rolüne veriyoruz.
-- app_user'a ise yalnızca gereken yetkileri vereceğiz.

CREATE TABLE app.customers (
    id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name   text        NOT NULL,
    email       text        NOT NULL UNIQUE,
    city        text,
    created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE app.orders (
	id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	customer_id bigint NOT NULL REFERENCES app.customers (id),
	status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'paid', 'shipped', 'cancelled')),
	total_amount numeric(12,2) NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
	created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE app.order_items (
    id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id      bigint        NOT NULL REFERENCES app.orders (id),
    product_name  text          NOT NULL,
    quantity      integer       NOT NULL CHECK (quantity > 0),
    unit_price    numeric(10,2) NOT NULL CHECK (unit_price >= 0)
);

-- Tekrar postgres kullanıcısına dönüyoruz. 
RESET ROLE;
