library(querytest); library(tibble); library(testthat)
sql <- readLines("sql/monthly_net_revenue.sql")
utc <- function(x) as.POSIXct(x, tz = "UTC")
orders <- tribble(
  ~order_id, ~amount, ~status,     ~created_at,
  1L, 100, "paid", utc("2024-01-15 10:00:00"),
  2L, 50, "paid", utc("2024-01-31 23:30:00"),
  3L, 80, "paid", utc("2024-02-02 09:00:00"))
refunds <- tribble(~order_id, ~refund_amount, 1L, 30, 1L, 10)
out <- run_mocked(sql, list(finance.orders = orders, finance.refunds = refunds), "postgres",
  schemas = list(finance.orders = c(created_at = "TIMESTAMP")), strict = TRUE)
str(out)
expected <- tibble(month = as.Date(c("2024-01-01", "2024-02-01")), n_orders = c(2L, 1L),
                   gross_revenue = c(150, 80), net_revenue = c(110, 80))
r <- tryCatch(expect_equal(as_tibble(out), expected), error = function(e) print(e))
r <- tryCatch(expect_identical(as_tibble(out), expected), error = function(e) print(e))
# zero-row refunds with schema
out0 <- run_mocked(sql, list(finance.orders = orders, finance.refunds = refunds[0,]), "postgres",
  schemas = list(finance.orders = c(created_at = "TIMESTAMP"), finance.refunds = c(order_id = "INT", refund_amount = "DOUBLE")), strict = TRUE)
out0
# zero-row with partial schema
r <- tryCatch(run_mocked(sql, list(finance.orders = orders, finance.refunds = refunds[0,]), "postgres",
  schemas = list(finance.orders = c(created_at = "TIMESTAMP"), finance.refunds = c(refund_amount = "DOUBLE")), strict = TRUE), error = function(e) print(e))
# Integer division trap: amounts typed as 100 (double) vs 100L
avg_sql <- "SELECT SUM(amount) / COUNT(*) AS avg_amt FROM orders"
run_mocked(avg_sql, list(orders = tibble(amount = c(10L, 15L))), "postgres")
run_mocked(avg_sql, list(orders = tibble(amount = c(10, 15))), "postgres")
# In real Postgres, amount would be NUMERIC; what does schema NUMERIC do?
run_mocked(avg_sql, list(orders = tibble(amount = c(10L, 15L))), "postgres", schemas = list(orders = c(amount = "NUMERIC(10,2)")))
