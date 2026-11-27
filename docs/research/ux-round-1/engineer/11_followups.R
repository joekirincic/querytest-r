library(querytest)
show <- function(label, expr) { cat("\n####", label, "\n"); r <- tryCatch(expr, error = function(e) {cat("ERROR class:", paste(class(e), collapse=", "), "\n"); cat(conditionMessage(e), "\n"); NULL}); if (!is.null(r)) print(r); invisible(r) }
m <- list(orders = data.frame(id = 1:2, amt = c(5L, 7L)))
show("multi-statement render", cat(render_mocked("SELECT 1 FROM orders; SELECT 2 FROM orders", m, "postgres"), "\n"))
show("multi-statement analyze", analyze("SELECT 1 FROM orders; SELECT 2 FROM orders", m, "postgres"))
show("schema key typo + strict", run_mocked("SELECT id FROM orders", m, "postgres", schemas = list(ordrs = c(id = "INT")), strict = TRUE))
show("MERGE target mock + strict", render_mocked("MERGE INTO analytics.fct t USING raw.orders s ON t.id = s.id WHEN MATCHED THEN UPDATE SET amt = s.amt", list(`raw.orders` = m$orders, `analytics.fct` = m$orders), "postgres", strict = TRUE))
show("MERGE analyze", analyze("MERGE INTO analytics.fct t USING raw.orders s ON t.id = s.id WHEN MATCHED THEN UPDATE SET amt = s.amt", list(`raw.orders` = m$orders, `analytics.fct` = m$orders), "postgres"))
show("div by zero gap?", translation_gaps(analyze("SELECT amt / 0 AS x FROM orders", m, "postgres"), "duckdb"))
show("integer div on mocks -> rendered", cat(render_mocked("SELECT amt / id AS x FROM orders", m, "postgres", target_dialect = "duckdb"), "\n"))
show("integer div with double mock -> gap?", translation_gaps(analyze("SELECT amt / id AS x FROM orders", list(orders = data.frame(id = c(1,2), amt = c(5,7))), "postgres"), "duckdb"))
show("integer div double mock run", run_mocked("SELECT amt / id AS x FROM orders", list(orders = data.frame(id = c(1,2), amt = c(5,7))), "postgres"))
show("int div through CTE (provable?)", translation_gaps(analyze("WITH a AS (SELECT amt, id FROM orders) SELECT amt / id AS x FROM a", m, "postgres"), "duckdb"))
show("int div through CTE run", run_mocked("WITH a AS (SELECT amt, id FROM orders) SELECT amt / id AS x FROM a", m, "postgres"))
show("int div on COUNT(*) (dbt avg idiom)", run_mocked("SELECT SUM(amt) / COUNT(*) AS avg FROM orders", m, "postgres"))
show("int div on COUNT(*) gaps", translation_gaps(analyze("SELECT SUM(amt) / COUNT(*) AS avg FROM orders", m, "postgres"), "duckdb"))
show("strict_translation on passthrough div", run_mocked("SELECT a / b AS r FROM real_t", list(), "postgres", strict_translation = TRUE))
cat("\n#### Postgres-specific constructs into DuckDB\n")
pg <- c(
  "SELECT DISTINCT ON (id) id, amt FROM orders ORDER BY id, amt DESC",
  "SELECT id, amt FROM orders WHERE amt > ANY(ARRAY[1,6])",
  "SELECT id::text || '-' || amt::text AS k FROM orders",
  "SELECT to_char(DATE '2024-01-05', 'YYYY-MM') AS m FROM orders",
  "SELECT date_trunc('month', TIMESTAMP '2024-01-05 10:00') AS m FROM orders",
  "SELECT generate_series(1,2) AS g FROM orders",
  "SELECT id FROM orders WHERE amt::numeric(10,2) > 5.5",
  "SELECT string_agg(id::text, ',' ORDER BY id) AS s FROM orders",
  "SELECT id, LAG(amt) OVER (ORDER BY id) AS prev FROM orders",
  "SELECT id, amt FROM orders ORDER BY amt DESC NULLS LAST LIMIT 1",
  "SELECT COALESCE(NULLIF(amt, 5), 0) AS a FROM orders",
  "SELECT id FROM orders WHERE id IN (SELECT id FROM orders WHERE amt > 6)",
  "SELECT (amt > 5)::int AS flag FROM orders",
  "SELECT md5(id::text) AS h FROM orders",
  "SELECT EXTRACT(epoch FROM TIMESTAMPTZ '2024-01-01 00:00:00+00') AS e FROM orders"
)
for (q in pg) show(q, run_mocked(q, m, "postgres"))
cat("\n#### Redshift / BigQuery constructs\n")
show("redshift GETDATE/DATEADD", run_mocked("SELECT DATEADD(day, 1, DATE '2024-01-01') AS d FROM orders", m, "redshift"))
show("redshift NVL / LISTAGG", run_mocked("SELECT NVL(NULL, amt) AS a, LISTAGG(id::varchar, ',') WITHIN GROUP (ORDER BY id) OVER () AS l FROM orders", m, "redshift"))
show("bigquery QUALIFY dedup", run_mocked("SELECT id, amt FROM `proj.raw.orders` QUALIFY ROW_NUMBER() OVER (PARTITION BY id ORDER BY amt DESC) = 1", list(`proj.raw.orders` = m$orders), "bigquery"))
show("bigquery SAFE_DIVIDE / DATE_TRUNC", run_mocked("SELECT SAFE_DIVIDE(amt, 0) AS x, DATE_TRUNC(DATE '2024-03-05', MONTH) AS m FROM `proj.raw.orders`", list(`proj.raw.orders` = m$orders), "bigquery"))
show("bigquery int division operator /", run_mocked("SELECT amt / id AS r, DIV(amt, id) AS d FROM `proj.raw.orders`", list(`proj.raw.orders` = m$orders), "bigquery"))
show("bigquery TIMESTAMP literal with tz", run_mocked("SELECT TIMESTAMP('2024-03-10 06:00:00', 'America/New_York') AS t FROM `proj.raw.orders`", list(`proj.raw.orders` = m$orders), "bigquery"))
show("bigquery UNNEST", run_mocked("SELECT x FROM `proj.raw.orders`, UNNEST([1,2]) AS x", list(`proj.raw.orders` = m$orders), "bigquery"))
