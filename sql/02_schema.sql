-- =====================================================================
-- 02_schema.sql
-- Purpose: Create the app schema and three tables owned by shop_owner.
-- Run in:  shopdb database, as the postgres user.
-- Turkish version with learning notes: sql/tr/02_schema.sql
-- =====================================================================

-- Create the schema. Its owner is shop_owner.
CREATE SCHEMA app AUTHORIZATION shop_owner;

-- Switch to the shop_owner role
SET ROLE shop_owner;

-- Create the tables as shop_owner.

-- In PostgreSQL, a table owner can drop the table and change its structure.
-- If the application user owned the tables, a bug or an attack could drop them.
-- That is why the tables belong to shop_owner, a role that cannot log in.
-- app_user only gets the privileges it needs.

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

-- Switch back to the postgres user.
RESET ROLE;
