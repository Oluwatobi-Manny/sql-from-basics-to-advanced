/*
DAY 11: DATA WAREHOUSING, STAR SCHEMA AND SCHEMA-ON-READ

ASSUMPTIONS:
- Use PostgreSQL syntax.
- Exclude cancelled orders from revenue and sales calculations unless a problem explicitly says otherwise.
- Revenue is calculated as quantity * unit_price.
- A returned line is an order item belonging to an order with status = 'returned'.
- A delivered line is an order item belonging to an order with status = 'delivered'.
- Return rate is calculated as returned lines divided by delivered plus returned lines, multiplied by 100.
*/

-- PROBLEM 1: BUILD A SMALL STAR SCHEMA
CREATE SCHEMA warehouse;

-- Create the following tables using CREATE TABLE ... AS.
-- A. dim_customer
CREATE TABLE warehouse.dim_customer AS
SELECT 
   customer_id,
   COALESCE(NULLIF(CONCAT_WS(' ', first_name, last_name), ''), 'Unknown') AS full_name, 
   city 
FROM customers;

-- B. dim_product
CREATE TABLE warehouse.dim_product AS 
SELECT
   p.product_id,
   p.name AS product_name,
   ca.name AS category_name,
   parent.name AS parent_category_name,
   p.unit_price AS price
FROM products p 
JOIN categories ca 
   ON p.category_id = ca.category_id
LEFT JOIN categories parent
   ON ca.parent_category_id = parent.category_id;

-- C. dim_date
CREATE TABLE warehouse.dim_date AS 
SELECT
   TO_CHAR(datum, 'YYYYMMDD')::INT AS date_key,
   datum AS full_date,
   EXTRACT(YEAR FROM datum)::INT AS year,
   EXTRACT(MONTH FROM datum)::INT AS month,
   TO_CHAR(datum, 'Month') AS month_name,
   EXTRACT(DOW FROM datum)::INT AS day_of_week, -- 0=Sunday, 6=Saturday
   TO_CHAR(datum, 'Day') AS day_name,
   CASE WHEN EXTRACT(ISODOW FROM datum) IN (6, 7) THEN TRUE ELSE FALSE END AS is_weekend
FROM generate_series(
   (SELECT MIN(order_date)::DATE FROM orders), 
   (SELECT MAX(order_date)::DATE FROM orders), 
   '1 day'::INTERVAL
) AS datum;

-- D. fact_order_items
CREATE TABLE warehouse.fact_order_items AS
SELECT
   oi.order_item_id,
   o.order_date,
   o.customer_id,
   oi.product_id,
   oi.quantity,
   oi.unit_price,
   (oi.quantity * oi.unit_price) as line_total,
   o.status
FROM orders o 
JOIN order_items oi 
   ON o.order_id = oi.order_id
;

-- PROBLEM 2: ADD KEYS AND RUN INTEGRITY CHECKS
-- Add primary keys and foreign keys to the star schema.
-- A. Primary keys:
ALTER TABLE warehouse.dim_customer
ADD CONSTRAINT pk_customer_id PRIMARY KEY (customer_id);

ALTER TABLE warehouse.dim_product
ADD CONSTRAINT pk_product_id PRIMARY KEY (product_id);

ALTER TABLE warehouse.dim_date
ADD CONSTRAINT pk_date_key PRIMARY KEY (date_key);

ALTER TABLE warehouse.fact_order_items
ADD CONSTRAINT pk_order_item_id PRIMARY KEY (order_item_id);

-- B. Foreign keys:
ALTER TABLE warehouse.fact_order_items
ADD CONSTRAINT fk_customer_id FOREIGN KEY (customer_id) REFERENCES warehouse.dim_customer(customer_id);

ALTER TABLE warehouse.fact_order_items
ADD CONSTRAINT fk_product_id FOREIGN KEY (product_id) REFERENCES warehouse.dim_product(product_id);

-- dim_date is a little dicey
ALTER TABLE warehouse.dim_date
ALTER COLUMN full_date TYPE DATE
USING full_date::DATE;

CREATE UNIQUE INDEX uq_dim_date_full_date
ON warehouse.dim_date ((full_date::DATE));

ALTER TABLE warehouse.fact_order_items
ADD COLUMN order_full_date DATE;

UPDATE warehouse.fact_order_items
SET order_full_date = order_date::DATE;

ALTER TABLE warehouse.fact_order_items
ADD CONSTRAINT fk_order_date FOREIGN KEY (order_full_date) REFERENCES warehouse.dim_date(full_date);

-- C. Integrity checks:
SELECT
   (SELECT COUNT(*) FROM warehouse.dim_customer) AS customer_count,
   (SELECT COUNT(*) FROM warehouse.dim_product) AS product_count,
   (SELECT COUNT(*) FROM warehouse.dim_date) AS date_count,
   (SELECT COUNT(*) FROM warehouse.fact_order_items) AS order_items_count;
/*Result
customer_count  | product_count | date_count | order_items_count
----------------+---------------+------------+-------------------
            100 |            11 |        299 |               349
*/

SELECT * FROM warehouse.dim_customer WHERE customer_id IS NULL;
SELECT * FROM warehouse.dim_product WHERE product_id IS NULL;
SELECT * FROM warehouse.dim_date WHERE date_key IS NULL;
SELECT * FROM warehouse.fact_order_items WHERE order_item_id IS NULL;

--All returns zero

SELECT customer_id, COUNT(*) AS duplicate_count 
FROM warehouse.dim_customer
GROUP BY customer_id
HAVING COUNT(*) > 1;

SELECT product_id, COUNT(*) AS duplicate_count
FROM warehouse.dim_product
GROUP BY product_id
HAVING COUNT(*) > 1;

SELECT date_key, COUNT(*) AS duplicate_count 
FROM warehouse.dim_date
GROUP BY date_key
HAVING COUNT(*) > 1;

SELECT order_item_id, COUNT(*) AS duplicate_count
FROM warehouse.fact_order_items
GROUP BY order_item_id
HAVING COUNT(*) > 1;

/* Result
customer_id | duplicate_count
-------------+-----------------
(0 rows)

product_id | duplicate_count
------------+-----------------
(0 rows)

date_key | duplicate_count
----------+-----------------
(0 rows)

order_item_id | duplicate_count
---------------+-----------------
(0 rows)
*/

SELECT child.*
FROM warehouse.fact_order_items AS child
LEFT JOIN warehouse.dim_customer AS parent
ON child.customer_id = parent.customer_id
WHERE parent.customer_id IS NULL AND child.customer_id IS NOT NULL; 

SELECT child.*
FROM warehouse.fact_order_items AS child
LEFT JOIN warehouse.dim_product AS parent
ON child.product_id = parent.product_id
WHERE parent.product_id IS NULL AND child.product_id IS NOT NULL;

SELECT child.*
FROM warehouse.fact_order_items AS child
LEFT JOIN warehouse.dim_date AS parent
ON child.order_full_date = parent.full_date
WHERE parent.full_date IS NULL AND child.order_date IS NOT NULL;

/* Result
order_item_id | order_date | customer_id | product_id | quantity | unit_price | line_total | status | order_full_date
---------------+------------+-------------+------------+----------+------------+------------+--------+-----------------
(0 rows)

order_item_id | order_date | customer_id | product_id | quantity | unit_price | line_total | status | order_full_date
---------------+------------+-------------+------------+----------+------------+------------+--------+-----------------
(0 rows)

order_item_id | order_date | customer_id | product_id | quantity | unit_price | line_total | status | order_full_date
---------------+------------+-------------+------------+----------+------------+------------+--------+-----------------
(0 rows)
*/

-- 