-- =====================================================================
-- 03_sample_data.sql
-- Purpose: Load repeatable synthetic data: 20 customers, 50 orders,
--          101 order items. The data values are in Turkish on purpose
--          (a Turkish online shop); they are not real people.
-- Run in:  shopdb database, as the postgres user.
-- Turkish version with learning notes: sql/tr/03_sample_data.sql
-- =====================================================================

-- 1) 20 test customers
--    example.com is a domain reserved for examples.
INSERT INTO app.customers (full_name, email, city)
SELECT 'Test Müşteri ' || g,
       'musteri' || g || '@example.com',
       (ARRAY['İstanbul', 'Ankara', 'İzmir', 'Bursa', 'Antalya'])[1 + g % 5]
FROM generate_series(1, 20) AS g;

-- 2) 50 orders, spread across the customers in turn
INSERT INTO app.orders (customer_id, status, created_at)
SELECT c.id,
       (ARRAY['pending', 'paid', 'shipped', 'cancelled'])[1 + g % 4],
       now() - g * interval '1 day'
FROM generate_series(1, 50) AS g
JOIN (SELECT id, row_number() OVER (ORDER BY id) AS rn
      FROM app.customers) AS c
  ON c.rn = 1 + g % 20;

-- 3) Each order gets 1 to 3 products
INSERT INTO app.order_items (order_id, product_name, quantity, unit_price)
SELECT o.id,
       (ARRAY['Klavye', 'Mouse', 'Monitör', 'Kulaklık', 'Webcam'])[1 + (o.id + i) % 5],
       1 + (o.id + i) % 3,
       (ARRAY[450, 250, 3200, 900, 1100])[1 + (o.id + i) % 5]
FROM app.orders AS o
CROSS JOIN generate_series(1, 1 + o.id % 3) AS i;

-- 4) Calculate each order's total from its items
UPDATE app.orders AS o
SET total_amount = s.total
FROM (SELECT order_id, sum(quantity * unit_price) AS total
      FROM app.order_items
      GROUP BY order_id) AS s
WHERE s.order_id = o.id;
