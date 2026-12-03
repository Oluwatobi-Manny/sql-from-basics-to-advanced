# SQL From Basics to Advanced

A 12-day, hands-on SQL portfolio built on PostgreSQL 16 and Docker. It starts with `SELECT` and ends with an executive reporting layer, star schema, and automated data quality checks. Every script answers a business question for **Zuri Market**, a fictional online retailer.

> Zuri Market is a fictional company and all data is synthetic. Read the full backstory in [scenario.md](https://github.com/Oluwatobi-Manny/sql-from-basics-to-advanced/blob/2c1c4c508be95612fd6cd37d9661c669932167fb/scenario.md) 

## What this project shows

- Writing correct, readable SQL for real business questions, not isolated exercises
- Stating assumptions up front (what counts as revenue, which orders are excluded) and applying them consistently
- Checking my own work: reconciliations, orphan checks, and data quality reports
- Explaining data engineering concepts clearly in writing

## Quick start

You need [Docker](https://docs.docker.com/get-docker/) installed.

```bash
git clone https://github.com/Oluwatobi-Manny/sql-from-basics-to-advanced.git
cd sql-from-basics-to-advanced
cp .env.example .env          # then set your own password in .env
docker compose up -d
docker exec -it sql_portfolio_db sh -c 'psql -U "$POSTGRES_USER" -d "${POSTGRES_DB:-$POSTGRES_USER}"'
```

The scripts in `init/` run automatically on the first start and create and load the tables. To reset to a clean state at any time:

```bash
docker compose down -v && docker compose up -d
```

## The dataset

| Table | Description |
| --- | --- |
| `customers` | Customers and their cities |
| `categories` | Category tree (parent and child categories) |
| `products` | Products with price and stock |
| `orders` | Orders with status and payment method |
| `order_items` | Line items; `unit_price` is the price at order time |

Order statuses: `delivered`, `shipped`, `pending`, `cancelled`, `returned`.

## The 12 days

Each day has a SQL script and a blog post. Scripts begin with a comment block listing their assumptions.

| Day | Script | SQL topics | Blog post |
| --- | --- | --- | --- |
| 1 | `01-basics/day-01.sql` | SELECT, WHERE, ORDER BY, LIMIT, COUNT, DISTINCT | Primary key vs foreign key |
| 2 | `01-basics/day-02.sql` | Aggregates, GROUP BY, HAVING | WHERE vs HAVING |
| 3 | `02-joins/day-03.sql` | INNER and LEFT joins, anti-joins | INNER JOIN vs LEFT JOIN |
| 4 | `03-intermediate/day-04.sql` | Subqueries, EXISTS, CTEs, CASE | Normalization and when to break it |
| 5 | `04-window-functions/day-05.sql` | ROW_NUMBER, RANK, LAG, running totals | GROUP BY vs window functions |
| 6 | `05-advanced/day-06.sql` | Deduplication, idempotent loads, recursive CTEs, gaps and islands | Idempotency in data pipelines |
| 7 | `05-advanced/day-07.sql` | Pivot and unpivot, sessionization, DISTINCT ON | OLTP vs OLAP |
| 8 | `06-performance/day-08.sql` | EXPLAIN ANALYZE, indexes, composite indexes | What is an index |
| 9 | `06-performance/day-09.sql` | Covering indexes, query rewrites, keyset pagination, materialized views | ETL vs ELT |
| 10 | `07-real-world/day-10.sql` | Cohort retention, incremental loads, rolling windows | Batch vs streaming |
| 11 | `07-real-world/day-11.sql` | Star schema, return rates, JSON schema-on-read | Data warehouse vs data lake |
| 12 | `07-real-world/day-12.sql` | Executive reporting views, customer segmentation, data quality checks | Data quality checks |

Blog posts live in [`00_fundamentals/`](00_fundamentals/) and are also published here:

- Day 1: [Primary key vs foreign key](https://medium.com/@saliutobi/primary-key-vs-foreign-key-a-simple-explanation-with-real-data-113edd06fe76)
- Day 2: [WHERE vs HAVING](https://medium.com/@saliutobi/where-vs-having-when-do-you-use-each-7bc8fa738474)
- Day 3: [INNER JOIN vs LEFT JOIN](https://medium.com/@saliutobi/where-vs-having-when-do-you-use-each-7bc8fa738474)
- Day 4: [Normalization](https://medium.com/@saliutobi/is-this-normalized-60b810ddbf00)
- Day 5: GROUP BY vs window functions
- Day 6: Idempotency
- Day 7: OLTP vs OLAP
- Day 8: What is an index
- Day 9: ETL vs ELT
- Day 10: Batch vs streaming
- Day 11: Data warehouse vs data lake
- Day 12: Data quality checks

## Skills demonstrated

- **Querying:** joins, subqueries, `EXISTS`, CTEs, recursive CTEs, `CASE`, conditional aggregation
- **Analytics:** window functions, cohort retention, sessionization, gaps and islands, rolling windows
- **Data quality:** deduplication, idempotent loads with `ON CONFLICT`, orphan checks, reconciliation, consolidated check reports
- **Performance:** reading `EXPLAIN ANALYZE`, B-tree and composite indexes, selectivity, covering indexes, keyset pagination, materialized views
- **Modeling:** star schema (fact and dimension tables), normalization trade-offs, schema-on-write vs schema-on-read with JSONB
- **Engineering habits:** Docker-based reproducible setup, re-runnable scripts, `.env` for secrets, small and meaningful commits

## Repository structure

```tree
.
├── 00-fundamentals/        # Blog posts
├── 01-basics/
├── 02-joins/
├── 03-intermediate/
├── 04-window-functions/
├── 05-advanced/
├── 06-performance/
├── 07-real-world/          # Cohorts, star schema, executive reporting
├── init/                   # Schema and seed data, loaded automatically by Docker
├── docker-compose.yml
├── .env.example
├── SCENARIO.md             # The Zuri Market story
└── README.md
```

## Notes

- **Practice tables:** the Day 8 and Day 9 scripts create a 1,000,000-row `orders_big` table (about 120 MB with indexes) to make performance differences visible. The scripts create it themselves, and you can drop it afterwards with `DROP TABLE orders_big;`.
- **Re-running scripts:** later scripts create their own schemas (`warehouse`, `reporting`) and drop them first, so you can run them again safely.
- **Execution times** in the comments were measured on my own machine and will differ on yours.

## Executive summary output

```SQL
SELECT * FROM reporting.executive_summary;

          metric           |    value
----------------------------+-------------
 active_customers           | 5
 average_order_value        | 6360.10
 cancellation_rate          | 0.16
 largest_customer_segment   | Lost
 low_stock_product_count    | 6
 return_rate                | 0.58
 top_revenue_category       | Electronics
 top_revenue_city           | New York
 total_non_cancelled_orders | 164
 total_revenue              | 978397.93
```

## About

Built by **Saliu Oluwatobi Emmanuel** as part of my transition into data engineering.

- GitHub: [Oluwatobi-Manny](https://github.com/Oluwatobi-Manny)
- LinkedIn: www.linkedin.com/in/oluwatobi-saliu
- Blog: https://medium.com/@saliutobi

## License

MIT. See [LICENSE](https://github.com/Oluwatobi-Manny/sql-from-basics-to-advanced/blob/main/LICENSE).