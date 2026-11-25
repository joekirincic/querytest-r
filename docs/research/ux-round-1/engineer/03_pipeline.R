library(querytest)
sql <- readLines("sql/fct_orders.sql")
orders <- data.frame(
  order_id    = c(1001L, 1001L, 1002L, 1003L),
  customer_id = c(1L, 1L, 2L, 99L),
  amount      = c(10.50, 12.25, 99.99, 5.00),
  currency    = c("USD","USD","USD","USD"),
  status      = c("paid","paid","refunded","paid"),
  updated_at  = as.POSIXct(c("2024-03-10 01:30:00","2024-03-10 06:00:00","2024-03-11 03:00:00","2024-03-12 04:59:59"), tz = "UTC")
)
dim_customer <- data.frame(
  customer_id = c(1L, 2L, 2L),
  segment = c("smb","ent","smb"),
  valid_from = as.Date(c("2020-01-01","2023-01-01","2020-01-01")),
  valid_to = as.Date(c(NA, NA, "2022-12-31")),
  is_current = c(TRUE, TRUE, FALSE)
)
cat("--- attempt 1: keys as bare names\n")
r <- tryCatch(run_mocked(sql, list(orders = orders, dim_customer = dim_customer), "postgres", strict = TRUE),
  error = function(e) { print(class(e)); conditionMessage(e) })
print(r)

cat("--- attempt 2: schema-qualified keys, with schemas\n")
mocks <- list(`raw.orders` = orders, `analytics.dim_customer` = dim_customer)
schemas <- list(`raw.orders` = c(updated_at = "TIMESTAMPTZ"),
                `analytics.dim_customer` = c(valid_from = "DATE", valid_to = "DATE"))
print(analyze(sql, mocks, "postgres", schemas = schemas))
r <- tryCatch(run_mocked(sql, mocks, "postgres", schemas = schemas, strict = TRUE),
  error = function(e) { print(class(e)); conditionMessage(e) })
print(r); if (is.data.frame(r)) str(r)
cat("\n--- rendered (postgres -> duckdb)\n")
cat(render_mocked(sql, mocks, "postgres", target_dialect = "duckdb", schemas = schemas))
cat("\n--- rendered (postgres -> postgres)\n")
cat(render_mocked(sql, mocks, "postgres", schemas = schemas))
cat("\n--- select_cte latest\n")
print(run_mocked(sql, mocks, "postgres", schemas = schemas, strict = TRUE, select_cte = "latest"))
