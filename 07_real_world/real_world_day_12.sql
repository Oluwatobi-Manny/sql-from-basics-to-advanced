/*
DAY 12: EXECUTIVE REPORTING, BUSINESS INTELLIGENCE AND DATA QUALITY

ASSUMPTIONS:
- Exclude cancelled orders from revenue, order count, customer activity, average order value and units sold unless a metric explicitly measures cancellations.
- Revenue is calculated as quantity * unit_price from order_items.
- Order count means COUNT(DISTINCT order_id), not the number of order-item rows.
- Customer count means the number of distinct customers with at least one qualifying non-cancelled order in the reporting period, unless otherwise stated.
- Average order value (AOV) is total revenue divided by the number of non-cancelled orders.
- Cancellation rate is cancelled orders divided by all orders, multiplied by 100.
- Return rate is returned order-item lines divided by delivered plus returned order-item lines, multiplied by 100. Keep this definition consistent unless a problem explicitly asks for a different basis.
- Assume products has a stock_quantity column. If your actual inventory table or stock column has a different name, use the correct one.
- Assume orders has a payment_method column. If payment_method is stored in a separate payments table, join through order_id instead.
- For the low-stock report, use 10 units as the low-stock threshold.
- Use the latest available order date in the dataset as the reference date for relative periods such as the last 90 days, recency and monthly reporting. This keeps the exercise reproducible.
- Use the last full calendar month and the calendar month immediately before it for month-over-month comparisons. Do not include the current partial month.
- Create the reporting schema before creating reporting.executive_summary.
- The dataset is a training dataset, so some segments, payment methods or categories may have no records. Handle missing values safely.
- Do not invent findings. The five CEO insights at the bottom must use actual numbers returned by your queries.
*/

-- PROBLEM 1: CEO: HEADLINE KPIs
-- Create a view for headline business performance.
DROP SCHEMA IF EXISTS reporting CASCADE;

CREATE SCHEMA IF NOT EXISTS reporting;

CREATE OR REPLACE VIEW reporting.headline_kpis AS
WITH aggregated_calc AS(
   SELECT
      ROUND(SUM(line_total) FILTER (WHERE status IS DISTINCT FROM 'cancelled'), 2) AS total_revenue,
      COUNT(DISTINCT order_id) FILTER (WHERE status IS DISTINCT FROM 'cancelled') AS order_count,
      COUNT(DISTINCT customer_id) FILTER (WHERE status IS DISTINCT FROM 'cancelled') AS customer_count,
      COUNT(order_id) AS total_orders,
      COUNT(order_id) FILTER (WHERE status = 'cancelled') AS cancelled_orders,
      COUNT(order_id) FILTER (WHERE status = 'returned') AS returned_lines,
      COUNT(order_id) FILTER (WHERE status = 'delivered') AS delivered_lines,
      COUNT(order_id) FILTER (WHERE status IN ('delivered', 'returned')) AS delivered_plus_returned_lines
   FROM (
      SELECT
         o.order_id,
         o.customer_id,
         o.status,
         (oi.quantity * oi.unit_price) AS line_total
      FROM orders o
      JOIN order_items oi
         ON o.order_id = oi.order_id
   ) AS order_lines
)
SELECT
   total_revenue,
   order_count,
      customer_count,
      ROUND(COALESCE(total_revenue::NUMERIC / NULLIF(order_count, 0), 0), 2) AS average_order_value,
      ROUND(COALESCE(cancelled_orders::NUMERIC / NULLIF(total_orders, 0), 0) * 100, 2) AS cancellation_rate,
      ROUND(COALESCE(returned_lines::NUMERIC / NULLIF(delivered_plus_returned_lines, 0), 0) * 100, 2) AS return_rate
   FROM aggregated_calc;

-- Create a second view for monthly performance.
CREATE OR REPLACE VIEW reporting.monthly_kpis AS
WITH monthly_aggregated AS (
   SELECT
      DATE_TRUNC('month', order_date)::DATE AS revenue_month,
      ROUND(SUM(line_total) FILTER (WHERE status IS DISTINCT FROM 'cancelled'), 2) AS total_revenue,
      COUNT(DISTINCT order_id) FILTER (WHERE status IS DISTINCT FROM 'cancelled') AS order_count,
      COUNT(DISTINCT customer_id) FILTER (WHERE status IS DISTINCT FROM 'cancelled') AS customer_count,
      COUNT(order_id) AS total_orders,
      COUNT(order_id) FILTER (WHERE status = 'cancelled') AS cancelled_orders,
      COUNT(order_id) FILTER (WHERE status = 'returned') AS returned_lines,
      COUNT(order_id) FILTER (WHERE status = 'delivered') AS delivered_lines,
      COUNT(order_id) FILTER (WHERE status IN ('delivered', 'returned')) AS delivered_plus_returned_lines
   FROM (
      SELECT
         o.order_id,
         o.order_date,
         o.customer_id,
         o.status,
         (oi.quantity * oi.unit_price) AS line_total
      FROM orders o
      JOIN order_items oi
         ON o.order_id = oi.order_id
   ) AS order_lines
   WHERE order_date < DATE_TRUNC('month', CURRENT_DATE) -- Exclude current partial month
   GROUP BY DATE_TRUNC('month', order_date)
)
SELECT
   revenue_month AS current_month,
   total_revenue AS current_month_revenue,
   LAG(total_revenue) OVER (ORDER BY revenue_month) AS prev_month_revenue,
   order_count AS current_month_order_count,
   LAG(order_count) OVER (ORDER BY revenue_month) AS prev_month_order_count,
   customer_count AS current_month_customer_count,
   LAG(customer_count) OVER (ORDER BY revenue_month) AS prev_month_customer_count,
   ROUND(COALESCE(total_revenue::NUMERIC / NULLIF(order_count, 0), 0), 2) AS average_order_value,
   LAG(ROUND(COALESCE(total_revenue::NUMERIC / NULLIF(order_count, 0), 0), 2)) OVER (ORDER BY revenue_month) AS prev_month_aov,
   ROUND(COALESCE(cancelled_orders::NUMERIC / NULLIF(total_orders, 0), 0), 2) AS cancellation_rate,
   LAG(ROUND(COALESCE(cancelled_orders::NUMERIC / NULLIF(total_orders, 0), 0), 2)) OVER (ORDER BY revenue_month) AS prev_month_cancellation_rate,
   ROUND(COALESCE(returned_lines::NUMERIC / NULLIF(delivered_plus_returned_lines, 0), 0), 2) AS return_rate,
   LAG(ROUND(COALESCE(returned_lines::NUMERIC / NULLIF(delivered_plus_returned_lines, 0), 0), 2)) OVER (ORDER BY revenue_month) AS prev_month_return_rate
FROM monthly_aggregated;

-- Using an incomplete month for month-over-month comparisons can be misleading. Hence, exclude the 
-- current parent month from monthly KPIs.

-- PROBLEM 2: CEO: WHERE THE MONEY COMES FROM
-- Create two revenue views.
-- A. Revenue by city
CREATE OR REPLACE VIEW reporting.revenue_by_city AS
WITH city_aggregated AS (
   SELECT
      COALESCE(NULLIF(TRIM(c.city), ''), 'Unknown') AS city,
      ROUND(SUM(oi.quantity * oi.unit_price) FILTER (WHERE o.status IS DISTINCT FROM 'cancelled'), 2) AS total_revenue,
      COUNT(DISTINCT o.order_id) FILTER (WHERE o.status IS DISTINCT FROM 'cancelled') AS order_count,
      COUNT(DISTINCT c.customer_id) FILTER (WHERE o.status IS DISTINCT FROM 'cancelled') AS customer_count
   FROM orders o
   JOIN order_items oi ON o.order_id = oi.order_id
   JOIN customers c ON o.customer_id = c.customer_id
   GROUP BY city
)
SELECT
   city,
   total_revenue,
   order_count,
   customer_count,
   COALESCE(ROUND(total_revenue::NUMERIC / NULLIF(SUM(total_revenue) OVER (), 0) * 100, 1), 0) AS revenue_share
FROM city_aggregated
ORDER BY total_revenue DESC;

-- B. Revenue by top-level category
CREATE OR REPLACE VIEW reporting.revenue_by_category AS
WITH RECURSIVE cat_tree AS(
   SELECT
      category_id,
      name,
      parent_category_id,
      category_id AS top_level_category_id,
      name AS root_category_name
   FROM categories
   WHERE parent_category_id IS NULL

   UNION ALL

   SELECT
      c.category_id,
      c.name AS category_name,
      c.parent_category_id,
      ct.top_level_category_id,
      ct.root_category_name
   FROM categories c
   JOIN cat_tree ct 
      ON c.parent_category_id = ct.category_id
),
category_aggregated AS (
   SELECT
      COALESCE(ct.root_category_name, p.name) AS top_level_category,
      p.name AS product_name,
      ROUND(SUM(oi.quantity * oi.unit_price) FILTER (WHERE o.status IS DISTINCT FROM 'cancelled'), 2) AS total_revenue,
      SUM(oi.quantity) FILTER (WHERE o.status IS DISTINCT FROM 'cancelled') AS units_sold,
      COUNT(DISTINCT oi.order_id) FILTER (WHERE o.status IS DISTINCT FROM 'cancelled') AS order_count
   FROM order_items oi
   JOIN products p ON oi.product_id = p.product_id
   JOIN cat_tree ct ON p.category_id = ct.category_id
   JOIN orders o ON oi.order_id = o.order_id
   GROUP BY top_level_category, p.name
)
SELECT
   top_level_category,
   SUM(total_revenue) AS total_revenue,
   SUM(units_sold) AS units_sold,
   SUM(order_count) AS order_count,
   COALESCE(ROUND(SUM(total_revenue)::NUMERIC / NULLIF(SUM(SUM(total_revenue)) OVER (), 0) * 100, 1), 0) AS revenue_share
FROM category_aggregated
GROUP BY top_level_category
ORDER BY top_level_category, revenue_share DESC;

-- These views should help the CEO understand which locations and product categories contribute most to
-- revenue.

-- PROBLEM 3: OPERATIONS: INVENTORY, CANCELLATIONS AND RETURNS
-- A. Low-stock products
CREATE OR REPLACE VIEW reporting.low_stock_products AS
WITH sales_last_90_days AS (
   SELECT
      oi.product_id,
      COALESCE(SUM(oi.quantity), 0) AS units_sold_last_90_days,
      COUNT(DISTINCT oi.order_id) AS order_count_last_90_days
   FROM order_items oi
   LEFT JOIN orders o
      ON oi.order_id = o.order_id
      AND o.status IS DISTINCT FROM 'cancelled'
   WHERE o.order_date >= (SELECT MAX(order_date) FROM orders) - INTERVAL '90 days'
   GROUP BY product_id
),
low_stock_products AS (
   SELECT
      p.product_id,
      p.name AS product_name,
      p.stock_quantity AS current_stock,
      units_sold_last_90_days,
      ROUND(COALESCE(units_sold_last_90_days::NUMERIC / NULLIF(90, 0), 0), 2) AS average_daily_units_sold
   FROM products p
   JOIN sales_last_90_days s
      ON p.product_id = s.product_id
)
SELECT
   product_id,
   product_name,
   current_stock,
   units_sold_last_90_days,
   ROUND(COALESCE(current_stock::NUMERIC /NULLIF(average_daily_units_sold, 0), NULL), 0)::INT AS estimated_days_of_stock_left
FROM low_stock_products
WHERE current_stock <= 10
ORDER BY estimated_days_of_stock_left ASC;

-- Simple sales-velocity estimates can help operations to restock and prioritize. However, the estimate is just a
-- rough guide not a promise. It assumes that sales will continue at the same rate as the last 90 days.
-- It does not account for seasonality, spikes or promotions that might occur.

-- B. Cancellation and return rates by payment method
CREATE OR REPLACE VIEW reporting.payment_method_performance AS
WITH payment_method_aggregated AS (
   SELECT
      o.payment_method,
      COALESCE(COUNT(DISTINCT oi.order_id), 0) AS total_orders,
      COALESCE(COUNT(DISTINCT oi.order_id) FILTER (WHERE o.status = 'cancelled'), 0) AS cancelled_orders,
      COALESCE(COUNT(DISTINCT oi.order_id) FILTER (WHERE o.status = 'delivered'), 0) AS delivered_lines,
      COALESCE(COUNT(DISTINCT oi.order_id) FILTER (WHERE o.status = 'returned'), 0) AS returned_lines,
      COALESCE(COUNT(DISTINCT oi.order_id) FILTER (WHERE o.status IN ('delivered', 'returned')), 0) AS delivered_returned_lines
   FROM orders o
   JOIN order_items oi
      ON o.order_id = oi.order_id
   GROUP BY o.payment_method
)
SELECT
   payment_method,
   total_orders,
   cancelled_orders,
   ROUND(COALESCE(cancelled_orders::NUMERIC / NULLIF(total_orders, 0) * 100, 0), 1) AS cancellation_rate,
   delivered_lines,
   ROUND(COALESCE(delivered_lines::NUMERIC / NULLIF(total_orders, 0) * 100, 0), 1) AS delivery_rate,
   returned_lines,
   ROUND(COALESCE(returned_lines::NUMERIC / NULLIF(delivered_returned_lines, 0) * 100, 0), 1) AS return_rate
FROM payment_method_aggregated
ORDER BY payment_method;

-- This view allows operations to identify payment methods that have higher cancellation or return rates.
-- Based off this, the operations team can investigate the reasons behind these trends and take corrective
-- actions such as improving payment processing or providing better cs for the affected payment methods.

-- PROBLEM 4: MARKETING: CUSTOMER SEGMENTATION
-- Create a customer segmentation view.
CREATE OR REPLACE VIEW reporting.customer_segments AS
WITH customer_orders AS (
   SELECT
      c.customer_id,
      c.signed_up::DATE AS signed_up_date,
      COALESCE(NULLIF(CONCAT_WS(' ', c.first_name, c.last_name), ''), 'Unknown') AS customer_name,
      COALESCE(NULLIF(TRIM(c.city), ''), 'Unknown') AS city,
      MAX(o.order_date)::DATE AS last_order_date,
      COUNT(DISTINCT o.order_id) AS frequency,
      COALESCE(ROUND(SUM(oi.quantity * oi.unit_price), 2), 0) AS total_spend
   FROM customers c
   JOIN orders o
      ON c.customer_id = o.customer_id
      AND o.status IS DISTINCT FROM 'cancelled'
   JOIN order_items oi
      ON o.order_id = oi.order_id
   GROUP BY c.customer_id, c.first_name, c.last_name, c.city
),
customer_segments AS (
   SELECT
      customer_id,
      customer_name,
      city,
      last_order_date,
      COALESCE((SELECT MAX(order_date)::DATE FROM orders) - signed_up_date, NULL) AS days_since_signup,
      COALESCE((SELECT MAX(order_date)::DATE FROM orders) - last_order_date, NULL) AS recency_days,
      frequency,
      total_spend
   FROM customer_orders
)
SELECT
   customer_id,
   customer_name,
   city,
   last_order_date,
   recency_days,
   frequency,
   total_spend,
   CASE
      WHEN frequency >= 5 AND total_spend >= 50000 THEN 'Champion'
      WHEN frequency >= 3 AND total_spend >= 20000 AND recency_days <= 90 THEN 'Loyal'
      WHEN days_since_signup <= 30 AND recency_days <= 30 THEN 'New Active User'
      WHEN days_since_signup <= 30 THEN 'New Inactive User'
      WHEN recency_days BETWEEN 31 AND 90 THEN 'AFhet risk'
      WHEN recency_days > 90 THEN 'Lost'
      ELSE 'Active'  -- Customers who don't fit any of the above categories but have made purchases.
   END AS customer_segment
FROM customer_segments;

-- Create a second view
CREATE OR REPLACE VIEW reporting.segment_performance AS
WITH segment_aggregated AS (
   SELECT
      customer_segment,
      COUNT(DISTINCT customer_id) AS customer_count,
      COALESCE(ROUND(SUM(total_spend), 2), 0) AS total_revenue
   FROM reporting.customer_segments
   GROUP BY customer_segment
)
SELECT
   customer_segment,
   customer_count,
   total_revenue,
   COALESCE(ROUND(total_revenue::NUMERIC / NULLIF(customer_count, 0), 2), 0) AS average_spend_per_customer,
   COALESCE(ROUND(total_revenue::NUMERIC / SUM(total_revenue) OVER() * 100, 1), 0) AS revenue_share
FROM segment_aggregated;

/* This view allows marketing to understand the distribution of customers across segments and their contribution
   and prioritize campaigns accordingly. For example:
   - Champions: reward and retain.
   - Loyal: encourage repeat purchases.
   - At risk: targeted re-engagement campaigns.
   - Lost: win-back campaigns.
   - New: onboarding and second-purchase campaigns.
*/

-- PROBLEM 5: FINANCE: MONTHLY REVENUE BY PAYMENT METHOD
-- Create a monthly revenue view by payment method.
CREATE OR REPLACE VIEW reporting.monthly_revenue_by_payment AS
WITH active_orders AS(
   SELECT 
      o.order_date,
      (oi.quantity * oi.unit_price) AS line_total,
      o.payment_method
   FROM orders o
   JOIN order_items oi
      ON o.order_id = oi.order_id
   WHERE o.status IS DISTINCT FROM 'cancelled'
),
monthly_revenue AS(
   SELECT
      DATE_TRUNC('month', order_date) AS month_start,
      TO_CHAR(DATE_TRUNC('month', order_date), 'Mon-YYYY') AS revenue_month,
      SUM(line_total) AS total_revenue,
      COALESCE(SUM(line_total) FILTER(WHERE payment_method = 'card'), 0.00) AS "card_revenue",
      COALESCE(SUM(line_total) FILTER(WHERE payment_method = 'bank_transfer'), 0.00) AS "bank_transfer_revenue",
      COALESCE(SUM(line_total) FILTER(WHERE payment_method = 'cash_on_delivery'), 0.00) AS "cash_on_delivery_revenue",
      COALESCE(SUM(line_total) FILTER(WHERE payment_method = 'wallet'), 0.00) AS "wallet_revenue",
      COALESCE(SUM(line_total) FILTER(WHERE payment_method = 'other'), 0.00) AS "other_revenue"
   FROM active_orders
   GROUP BY DATE_TRUNC('month', order_date)
)
SELECT 
   revenue_month,
   total_revenue,
   card_revenue,
   COALESCE(ROUND(card_revenue::NUMERIC / NULLIF(total_revenue, 0) *100, 1), 0) AS card_share,
   bank_transfer_revenue,
   COALESCE(ROUND(bank_transfer_revenue::NUMERIC / NULLIF(total_revenue, 0) *100, 1), 0) AS bank_transfer_revenue_share,
   cash_on_delivery_revenue,
   COALESCE(ROUND(cash_on_delivery_revenue::NUMERIC / NULLIF(total_revenue, 0) *100, 1), 0) AS cash_on_delivery_share,
   wallet_revenue,
   COALESCE(ROUND(wallet_revenue::NUMERIC / NULLIF(total_revenue, 0) *100, 1), 0) AS wallet_revenue_share,
   other_revenue,
   COALESCE(ROUND(other_revenue::NUMERIC / NULLIF(total_revenue, 0) *100, 1), 0) AS other_revenue_share
FROM monthly_revenue
ORDER BY month_start;

-- This view allows finance teams to monitor the contribution of each payment channel over time, 
-- identifying trends and shifts in customer payment preferences. It provides insights into revenue
-- distribution across different payment methods, enabling data-driven decisions regarding payment option
-- optimization and resource allocation.

-- PROBLEM 6: DATA QUALITY: CONSOLIDATED CHECK REPORT
-- Write one query that uses UNION ALL to return each data quality check as a row.
WITH checks AS(
SELECT
   'Order items with no matching order' AS check_name,
   COUNT(*) AS failed_rows
FROM order_items oi
WHERE NOT EXISTS (SELECT 1 FROM orders o WHERE o.order_id = oi.order_id)

UNION ALL

SELECT
   'Order items with no matching product' AS check_name,
   COUNT(*) AS failed_rows
FROM order_items oi
WHERE NOT EXISTS (SELECT 1 FROM products p WHERE p.product_id = oi.product_id)

UNION ALL

SELECT
   'Order with no matching items' AS check_name,
   COUNT(*) AS failed_rows
FROM orders o
WHERE NOT EXISTS (SELECT 1 FROM order_items oi WHERE o.order_id = oi.order_id)

UNION ALL

SELECT
   'Non-positive quantities' AS check_name,
   COUNT(*) AS failed_rows
FROM order_items oi
WHERE oi.quantity <= 0

UNION ALL

SELECT
   'Non-positive prices' AS check_name,
   COUNT(*) AS failed_rows
FROM order_items oi
WHERE oi.unit_price <= 0

UNION ALL

SELECT
   'Duplicate customer emails' AS check_name,
   COUNT(*) AS failed_rows
FROM customers c
WHERE c.email IN (
   SELECT c2.email FROM customers AS c2 
   GROUP BY c2.email
   HAVING COUNT(c2.email) > 1
)

UNION ALL

SELECT
   'Customers with no city' AS check_name,
   COUNT(*) AS failed_rows
   FROM customers c
   WHERE city IS NULL
      OR city ~ '^\s|\s$'
)
SELECT
   check_name,
   failed_rows,
   CASE WHEN failed_rows = 0 THEN 'Pass' ELSE 'Fail' END AS status
FROM checks
ORDER BY check_name;

-- Consolidated data quality report: runs all checks in one query and returns one row per check with a
-- failed-row count and a PASS/FAIL status. A single report is useful for monitoring pipelines because:
-- One place to look: after each load, a quick scan shows whether anything broke, instead of running checks one by one.
-- Problems are caught early: orphaned records, missing keys or dirty values are found before they reach
-- dashboards, segments or revenue reports and distort the numbers.
-- Upstream issues are easier to trace: a failing check points to a specific source table or load step, such as a feed that dropped
-- parent records or a form that stopped trimming input.

--PROBLEM 7: ONE-PAGE SUMMARY: EXECUTIVE SUMMARY VIEW
CREATE OR REPLACE VIEW reporting.executive_summary AS 
WITH executive_summary AS(
   SELECT
      'total_revenue' AS metric, 
      total_revenue::TEXT AS value 
   FROM reporting.headline_kpis
   
   UNION ALL
   
   SELECT 
      'total_non_cancelled_orders', 
      order_count::TEXT 
   FROM reporting.headline_kpis
   
   UNION ALL
   
   SELECT
      'active_customers',
      COALESCE((
         SELECT customer_count::TEXT
         FROM reporting.headline_kpis), '0')
   
   UNION ALL
   
   SELECT
      'average_order_value', 
      ROUND(average_order_value::NUMERIC, 2)::TEXT 
   FROM reporting.headline_kpis
   
   UNION ALL
   
   SELECT 
      'cancellation_rate',
      cancellation_rate::TEXT
   FROM reporting.headline_kpis
   
   UNION ALL
   
   SELECT
      'return_rate',
      return_rate::TEXT
   FROM reporting.headline_kpis
   
   UNION ALL
   
   (SELECT 
      'top_revenue_city',
      city::TEXT 
   FROM reporting.revenue_by_city
   ORDER BY total_revenue DESC
   LIMIT 1)
   
   UNION ALL
   
   (SELECT
      'top_revenue_category',
      top_level_category::TEXT 
   FROM reporting.revenue_by_category 
   ORDER BY total_revenue DESC
   LIMIT 1)
   
   UNION ALL
   (SELECT 
      'largest_customer_segment',
      customer_segment::TEXT
   FROM reporting.segment_performance
   ORDER BY customer_count DESC
   LIMIT 1)
   
   UNION ALL
   
   SELECT
      'low_stock_product_count', 
      COUNT(product_id)::TEXT
      FROM reporting.low_stock_products
)
SELECT
   metric,
   value
FROM executive_summary
ORDER BY metric;

-- Decision-makers scan the executive summary in seconds, so each metric answer a question they act on 
-- (revenue, order volume, cancellations, returns, stock risk), not describe how the pipeline works.
-- Too many numbers bury the important ones, and a real problem in one metric gets lost among a dozen that are fine.
-- A stable, small set can be compared month to month, so trends are easy to see and everyone reads the same figures.

-- PROBLEM 8: WRITTEN INSIGHTS: FIVE CEO FINDINGS
/*
1. Revenue performance:
   Total revenue is 978,397.93 USD. Last full month's revenue was 48,699.90 against 55,699.86 the month
   before, a 12.6% decrease.
   
   Recommendation: Aim the recovery effort at the Lost segment (finding 4) instead of running broad 
   marketing, since the decline lines up with customers who have stopped ordering.

2. Revenue concentration:
   Electronics contributed 72% of total revenue and New York contributed 14.3%.
   
   Recommendation: Keep investing in Electronics and test promotions in New York. Because 72% of revenue
   sits in one category, also track the other top-level category (Home Appliances) to reduce dependence.

3. Operations:
   6 products are below the stock threshold. The most urgent is the Double Door Refrigerator: 6 units
   in stock, 36 sold in the last 90 days, about 15 days of stock left at that pace (a sales-velocity
   estimate, not a guaranteed stockout date).
   
   Recommendation: Reorder the refrigerator first so delivery lands before the 15-day estimate, then
   restock the other five in order of days left.
   
4. Customer behavior:
   The Lost segment ranks highest by : 48 customers, 59.25% of customers and 50% of revenue.
   
   Recommendation: Prioritize a win-back campaign for Lost customers, starting with those who spent the
   most, and track how many place an order within 30 days of contact.
   
5. Risk and data quality:
   The cancellation rate is 0.16% and the return rate is 0.58%. 
   1 data quality check failed: orders with no order items.
   
   Recommendation: Count the affected orders and the revenue they carry. Orders without items inflate the
   order count and understate average order value (6,353.23), so fix the source before relying on those
   figures.
*/