library(querytest)
set.seed(1)
mk <- function(n) data.frame(
  order_id = sample.int(n %/% 2, n, replace = TRUE),
  customer_id = sample.int(500L, n, replace = TRUE),
  amount = round(runif(n, 1, 500), 2),
  currency = "USD", status = sample(c("paid","refunded","pending"), n, TRUE),
  note = ifelse(runif(n) < 0.2, NA, "x"),
  updated_at = as.POSIXct("2024-01-01", tz = "UTC") + sample.int(1e7, n)
)
sql <- readLines("sql/fct_orders.sql")
sql <- sub("updated_at AT TIME ZONE 'America/New_York'", "updated_at", sql, fixed = TRUE)  # avoid ICU
dim <- data.frame(customer_id = 1:500, segment = "smb", valid_from = as.Date("2020-01-01"), valid_to = as.Date(NA), is_current = TRUE)
sch <- list(`raw.orders` = c(updated_at = "TIMESTAMP"), `analytics.dim_customer` = c(valid_from = "DATE", valid_to = "DATE"))
invisible(run_mocked("SELECT 1 AS x FROM t", list(t = data.frame(a = 1L)), "duckdb"))  # warm python
for (n in c(100, 1000, 5000, 20000)) {
  o <- mk(n); mocks <- list(`raw.orders` = o, `analytics.dim_customer` = dim)
  t_r <- system.time(s <- render_mocked(sql, mocks, "postgres", target_dialect = "duckdb", schemas = sch))[["elapsed"]]
  t_run <- system.time(res <- tryCatch(run_mocked(sql, mocks, "postgres", schemas = sch), error = function(e) conditionMessage(e)))[["elapsed"]]
  con <- DBI::dbConnect(duckdb::duckdb()); DBI::dbExecute(con, "CREATE SCHEMA raw"); DBI::dbExecute(con, "CREATE SCHEMA analytics")
  t_tbl <- system.time({ DBI::dbWriteTable(con, DBI::Id(schema="raw", table="orders"), o); DBI::dbWriteTable(con, DBI::Id(schema="analytics", table="dim_customer"), dim)
                         r2 <- DBI::dbGetQuery(con, sub("DATE_TRUNC('day', updated_at)", "DATE_TRUNC('day', updated_at)", paste(sql, collapse="\n"), fixed=TRUE)) })[["elapsed"]]
  DBI::dbDisconnect(con, shutdown = TRUE)
  cat(sprintf("n=%6d  render=%.2fs  run_mocked=%.2fs  sql_chars=%9d  rows_out=%s | baseline dbWriteTable+query=%.2fs rows=%d\n", n, t_r, t_run, nchar(s), if (is.data.frame(res)) nrow(res) else substr(res,1,120), t_tbl, nrow(r2)))
  if (is.data.frame(res)) cat("   identical to baseline:", isTRUE(all.equal(res[order(res$order_id),c("order_id","signed_amount")], r2[order(r2$order_id),c("order_id","signed_amount")], check.attributes=FALSE)), "\n")
}
cat("\n-- wide table: 1000 rows x 60 cols\n")
w <- as.data.frame(matrix(1L, 1000, 60)); 
print(system.time(run_mocked("SELECT COUNT(*) AS n FROM w", list(w = w), "postgres")))
cat("\n-- per-call overhead, tiny mock, 200 calls\n")
print(system.time(for (i in 1:200) run_mocked("SELECT a FROM t", list(t = data.frame(a = 1L)), "postgres")))
