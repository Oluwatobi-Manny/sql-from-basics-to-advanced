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
DROP SCHEMA IF EXISTS warehouse CASCADE;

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
   TO_CHAR(datum, 'FMMonth') AS month_name,
   EXTRACT(DOW FROM datum)::INT AS day_of_week, -- 0=Sunday, 6=Saturday
   TO_CHAR(datum, 'FMDay') AS day_name,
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
   oi.order_id,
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

-- Fact table row counts and dimension relationship are important for validating data warehouse integrity
-- for ETL processes and ensure have recorded the expected records without missing or duplicated records.
-- Dimension relationships ensure that every fact record connects correctly to the dimension table.

-- PROBLEM 3: RETURN RATE BY CATEGORY
-- Using only the star schema, calculate return rate by category and show three measures:
-- (Return rate by lines, Return rate by units and Return rate by revenue)
WITH fulfilled_order AS (
   SELECT
      dp.category_name AS category_name,
      fc.status AS status,
      fc.quantity AS quantity,
      fc.unit_price AS unit_price,
      (fc.quantity * fc.unit_price) AS line_total
   FROM warehouse.fact_order_items AS fc
   LEFT JOIN warehouse.dim_product AS dp
      ON fc.product_id = dp.product_id
   WHERE fc.status IN ('delivered', 'returned')
),
aggregated_cat AS(
   SELECT
      category_name,
      COALESCE(COUNT(*) FILTER (WHERE status ='returned'), 0) AS returned_lines,
      COUNT(*) AS fulfilled_lines,
      COALESCE(SUM(line_total) FILTER(WHERE status = 'returned'), 0) AS returned_revenue,
      SUM(line_total) AS fulfilled_revenue,
      COALESCE(SUM(quantity) FILTER(WHERE status = 'returned'), 0) AS returned_quantity,
      SUM(quantity) AS fulfilled_quantity
   FROM fulfilled_order
   GROUP BY category_name
)
SELECT
   category_name,
   ROUND(returned_lines::NUMERIC / NULLIF(fulfilled_lines, 0) * 100, 2) AS return_rate_line,
   ROUND(returned_revenue::NUMERIC / NULLIF(fulfilled_revenue, 0) * 100, 2) AS return_rate_revenue,
   ROUND(returned_quantity::NUMERIC / NULLIF(fulfilled_quantity, 0) * 100, 2) AS return_rate_quantity
FROM aggregated_cat;

-- PROBLEM 4: TOP 3 PRODUCTS BY REVENUE IN EACH CATEGORY
WITH fulfilled_order AS (
   SELECT
      dp.category_name AS category_name,
      dp.product_id AS product_id,
      dp.product_name AS product_name,
      (fc.quantity * fc.unit_price) AS line_total
   FROM warehouse.fact_order_items AS fc
   LEFT JOIN warehouse.dim_product AS dp
      ON fc.product_id = dp.product_id
   WHERE fc.status NOT IN ('cancelled', 'returned')
),
aggregated_cat AS(
   SELECT
      category_name,
      product_id,
      product_name,
      SUM(line_total) AS revenue
   FROM fulfilled_order
   GROUP BY category_name, product_id, product_name
),
ranked_revenue AS (
   SELECT
      category_name,
      product_id,
      product_name,
      revenue,
      ROUND(
         (revenue::NUMERIC / NULLIF(SUM(revenue) OVER (PARTITION BY category_name), 0)) * 100,
      2) AS pct_of_category_revenue,
      DENSE_RANK() OVER (PARTITION BY category_name ORDER BY revenue DESC) AS revenue_rank
   FROM aggregated_cat
)
SELECT *
FROM ranked_revenue
WHERE revenue_rank <=3
ORDER BY category_name, revenue_rank;

-- ROW_NUMBER assigns unique sequential numbers to products even when there is a tied revenue.
-- RANK assigns the same rank to products with tied revenue but skips the next rank e.g.: 1, 2, 2, 4
-- DENSE_RANK assigns the same rank to products with tied revenue but does not skip subsequent ranks.

-- PROBLEM 5: REVENUE BY TOP-LEVEL CATEGORY
-- Roll revenue up to the top-level category.
SELECT
   COALESCE(p.parent_category_name, p.category_name) AS category,
   COALESCE(p.category_name, '>> Parent-Level Subtotal') AS subcategory,
   COALESCE(p.product_name, '>> Product Subtotal') AS product_name, 
   SUM(fc.quantity * fc.unit_price) AS revenue,
   GROUPING(p.parent_category_name) AS is_grand_total,
   GROUPING(p.category_name) AS is_parent_total 
FROM warehouse.fact_order_items fc 
INNER JOIN warehouse.dim_product p 
   ON fc.product_id = p.product_id
WHERE status NOT IN ('returned', 'cancelled') 
GROUP BY ROLLUP (p.parent_category_name, p.category_name, p.product_name) 
ORDER BY
   p.parent_category_name NULLS LAST, 
   p.category_name NULLS LAST, 
   revenue DESC;

-- A recursive CTE is a better pick when your data has a hierarchical or parent-child relationship
-- where the number of levels is unknown, variable, or can change over time.

-- PROBLEM 6: REVENUE BY DAY OF THE WEEK AND WEEKDAY VS WEEKEND
-- Using dim_date, calculate revenue by day of the week.
--A. Revenue by day of the week:
SELECT
   fc.order_full_date,
   dd.day_of_week,
   dd.day_name, 
   sum(fc.quantity * fc.unit_price) AS revenue
FROM warehouse.fact_order_items fc
LEFT JOIN warehouse.dim_date dd
   ON fc.order_full_date = dd.full_date
WHERE status IS DISTINCT FROM 'cancelled'
GROUP BY order_full_date, day_of_week, day_name
ORDER BY order_full_date, day_of_week;

-- B. Weekday versus weekend:
WITH weekend_flag AS(
   SELECT
      order_full_date,
      day_name,
      is_weekend,
      COUNT(DISTINCT order_id) AS total_orders,
      SUM(quantity * unit_price) AS revenue
   FROM warehouse.fact_order_items fc
   LEFT JOIN warehouse.dim_date dd
      ON fc.order_full_date = dd.full_date
   WHERE status IS DISTINCT FROM 'cancelled'
   GROUP BY order_full_date, day_name, is_weekend
)
SELECT
   SUM(revenue) FILTER (WHERE is_weekend = 't') AS weekend_revenue,
   SUM(revenue) FILTER (WHERE is_weekend = 'f') AS weekday_revenue,
   SUM(total_orders) FILTER (WHERE is_weekend = 't') AS weekend_orders,
   SUM(total_orders) FILTER (WHERE is_weekend = 'f') AS weekday_orders
FROM weekend_flag;

-- A date dimension is useful because of consistent calendar attributes, reusable date filters,
-- easier to report by months, quarters, weekdays and weekend. It also avoids repeated date calculations
-- in every query

-- PROBLEM 7: DATA LAKE STYLE: CREATE raw_orders_json
-- Create a table named raw_orders_json with a single JSONB column.
CREATE TABLE IF NOT EXISTS warehouse.raw_orders_json(
   id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
   raw_data JSONB NOT NULL,
   ingested_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_raw_orders_gin ON warehouse.raw_orders_json USING GIN (raw_data);

INSERT INTO warehouse.raw_orders_json (raw_data)
SELECT
   jsonb_build_object(
      'order_id', o.order_id,
      'customer_id', o.customer_id,
      'order_date', o.order_date,
      'status', o.status,
      'items', COALESCE(
            jsonb_agg(
               jsonb_build_object(
                  'product_id', oi.product_id,
                  'quantity', oi.quantity,
                  'unit_price', oi.unit_price,
                  'line_total', ROUND(oi.quantity * oi.unit_price, 2)
            )
         ) FILTER (WHERE oi.product_id IS NOT NULL), '[]'::JSONB
      )
   )
FROM orders o
LEFT JOIN order_items oi
   ON o.order_id = oi.order_id
GROUP BY o.order_id, o.customer_id, o.order_date, o.status;


-- Inspect a few rows to confirm that each JSON document contains the expected order information and items.
SELECT
   (r.raw_data ->> 'order_id')::INT AS order_id,
   (r.raw_data ->> 'order_date')::DATE AS order_date,
   (r.raw_data ->> 'customer_id')::INT AS customer_id,
   r.raw_data ->> 'status' AS status,
   (item ->> 'product_id')::INT AS product_id,
   (item ->> 'quantity')::INT AS quantity,
   (item ->> 'unit_price')::NUMERIC(12,2) AS unit_price,
   (item ->> 'line_total')::NUMERIC(12,2) AS line_total
FROM warehouse.raw_orders_json r
LEFT JOIN LATERAL jsonb_array_elements(
   COALESCE (NULLIF(r.raw_data -> 'items', 'null'::JSONB), '[]'::JSONB)
) AS item ON TRUE
WHERE r.raw_data @> '{"order_id": 86}'::JSONB

EXCEPT

SELECT
   order_id,
   order_full_date,
   customer_id,
   status,
   product_id,
   quantity,
   unit_price,
   (quantity * unit_price) AS line_total
FROM warehouse.fact_order_items
WHERE order_id = 86;

/* Result
order_id | order_date | customer_id | status | product_id | quantity | unit_price | line_total
---------+------------+-------------+--------+------------+----------+------------+------------
(0 rows)
*/

-- PROBLEM 8. SCHEMA-ON-READ: REVENUE PER CUSTOMER AND RECONCILIATION
-- Query raw_orders_json to calculate total revenue per customer.
-- A. Revenue from JSON documents:
WITH extracted AS(
   SELECT
      (r.raw_data ->> 'customer_id')::INT AS customer_id,
      (item ->> 'line_total')::NUMERIC(12,2) AS line_total
   FROM warehouse.raw_orders_json r
   LEFT JOIN LATERAL jsonb_array_elements(
      COALESCE (NULLIF(r.raw_data -> 'items', 'null'::JSONB), '[]'::JSONB)
   ) AS item ON TRUE
   WHERE (r.raw_data ->> 'status') IS DISTINCT FROM 'cancelled'
)
SELECT
   customer_id,
   ROUND(COALESCE(SUM(line_total), 0), 2) AS total_revenue
FROM extracted
GROUP BY customer_id
ORDER BY customer_id;

-- B. Revenue from the star schema
SELECT
   customer_id,
   ROUND(COALESCE(SUM(line_total), 0), 2) AS total_revenue
FROM warehouse.fact_order_items
WHERE status IS DISTINCT FROM 'cancelled'
GROUP BY customer_id
ORDER BY customer_id;

-- C. Reconcile both results:
WITH extracted AS(
   SELECT
      (r.raw_data ->> 'customer_id')::INT AS customer_id,
      (item ->> 'line_total')::NUMERIC(12,2) AS line_total
   FROM warehouse.raw_orders_json r
   LEFT JOIN LATERAL jsonb_array_elements(
      COALESCE (NULLIF(r.raw_data -> 'items', 'null'::JSONB), '[]'::JSONB)
   ) AS item ON TRUE
   WHERE (r.raw_data ->> 'status') IS DISTINCT FROM 'cancelled'
)
SELECT
   customer_id,
   ROUND(COALESCE(SUM(line_total), 0), 2) AS total_revenue
FROM extracted
GROUP BY customer_id

EXCEPT

SELECT
   customer_id,
   ROUND(COALESCE(SUM(line_total), 0), 2) AS total_revenue
FROM warehouse.fact_order_items
WHERE status IS DISTINCT FROM 'cancelled'
GROUP BY customer_id
ORDER BY customer_id;

-- To compare side by side, we use a FULL OUTER JOIN
WITH extracted AS(
   SELECT
      (r.raw_data ->> 'customer_id')::INT AS customer_id,
      (item ->> 'line_total')::NUMERIC(12,2) AS line_total
   FROM warehouse.raw_orders_json r
   LEFT JOIN LATERAL jsonb_array_elements(
      COALESCE (NULLIF(r.raw_data -> 'items', 'null'::JSONB), '[]'::JSONB)
   ) AS item ON TRUE
   WHERE (r.raw_data ->> 'status') IS DISTINCT FROM 'cancelled'
),
raw_totals AS(
   SELECT
      customer_id,
      ROUND(COALESCE(SUM(line_total), 0), 2) AS total_revenue
   FROM extracted
   GROUP BY customer_id
),
facts_total AS (
   SELECT
      customer_id,
      ROUND(COALESCE(SUM(line_total), 0), 2) AS total_revenue
   FROM warehouse.fact_order_items
   WHERE status IS DISTINCT FROM 'cancelled'
   GROUP BY customer_id
)
SELECT
   COALESCE(r.customer_id, f.customer_id) AS customer_id,
   r.total_revenue AS raw_revenue,
   f.total_revenue AS fact_revenue,
   COALESCE(r.total_revenue, 0) - COALESCE(f.total_revenue, 0) AS difference
FROM raw_totals r
FULL OUTER JOIN facts_total f
   ON r.customer_id = f.customer_id
WHERE r.total_revenue IS DISTINCT FROM f.total_revenue
ORDER BY customer_id;
/*
This demonstrates the difference between schema-on-write and schema-on-read.

Schema-on-write:
   - The star schema defines the structure before analytical queries use the data.
   - Data is organized into dimension and fact tables.
   - Relationships and data types are explicit.
   - This makes repeated analytical queries easier to structure and validate.

Schema-on-read:
   - The JSON documents preserve order details in a flexible structure.
   - The structure is interpreted when a query reads the data.
   - jsonb_array_elements allows you to expand nested order items when needed.
   - This offers flexibility but requires more extraction and validation during queries.

The JSON format (in most case) acts as the source of raw data while the star schema is the transformed copy
so any bug in extraction or filtering can cause differences in results. Schema-on-write ensures structure
not completeness. This means that duplicated or mistyped data formats can corrupt the data. Schema-on-read
only notices this error at query where unreconciled revenue gaps makes the model untrustworthy for leadership.
Hence, to ensure the completeness and correctness of dat, reconciliation is necessary.

The same business metric should produce the same result regardless of whether the underlying data is 
stored in a structured star schema or a flexible JSON format.
*/