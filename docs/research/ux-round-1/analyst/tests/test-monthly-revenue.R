library(testthat)
library(querytest)
library(tibble)

sql <- readLines(file.path("..", "sql", "monthly_net_revenue.sql"))

utc <- function(x) as.POSIXct(x, tz = "UTC")

mock_orders <- function() tribble(
  ~order_id, ~amount, ~status,     ~created_at,
  1L,        100,     "paid",      utc("2024-01-15 10:00:00"),
  2L,        50,      "paid",      utc("2024-01-31 23:30:00"),
  3L,        80,      "paid",      utc("2024-02-02 09:00:00"),
  4L,        20,      "cancelled", utc("2024-02-03 09:00:00"),
  5L,        999,     "paid",      utc("2023-12-31 23:59:59")
)
mock_refunds <- function() tribble(
  ~order_id, ~refund_amount,
  1L,        30,
  1L,        10      # two partial refunds on the same order
)
schemas <- list(finance.orders = c(created_at = "TIMESTAMP"))

run <- function(orders = mock_orders(), refunds = mock_refunds(), ...) {
  run_mocked(sql, list(finance.orders = orders, finance.refunds = refunds), "postgres",
             schemas = schemas, strict = TRUE, ...)
}

test_that("net revenue subtracts all partial refunds once", {
  out <- run()
  expect_equal(out$month, as.Date(c("2024-01-01", "2024-02-01")))
  expect_equal(out$gross_revenue, c(150, 80))
  expect_equal(out$net_revenue, c(110, 80))
})

test_that("whole result matches a tibble", {
  out <- run()
  expect_equal(
    out,
    tibble(month = as.Date(c("2024-01-01", "2024-02-01")),
           n_orders = c(2L, 1L),
           gross_revenue = c(150, 80),
           net_revenue = c(110, 80))
  )
})

test_that("refund CTE collapses to one row per order", {
  out <- run(select_cte = "order_refunds")
  expect_equal(nrow(out), 1)
  expect_equal(out$refunded, 40)
})

test_that("no refunds at all", {
  out <- run(refunds = mock_refunds()[0, ])
  expect_equal(out$net_revenue, out$gross_revenue)
})
