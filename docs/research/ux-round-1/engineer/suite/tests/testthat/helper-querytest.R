library(querytest)
testthat::local_edition(3)
skip_if_no_querytest <- function() {
  if (querytest_available()) return(invisible(TRUE))
  if (identical(Sys.getenv("REQUIRE_QUERYTEST"), "true")) testthat::fail("REQUIRE_QUERYTEST set but Python side unavailable")
  testthat::skip("querytest's Python side is not available")
}
sql_path <- function(f) normalizePath(file.path(testthat::test_path(), "..", "..", "sql", f))
# team-wide wrapper I'd immediately have to write
mocked <- function(file, mocks, ..., schemas = NULL) {
  run_mocked(readLines(sql_path(file)), mocks, source_dialect = "postgres", schemas = schemas, strict = TRUE, ...)
}
fx_orders <- function(...) {
  d <- data.frame(order_id = c(1001L, 1001L, 1002L), customer_id = c(1L, 1L, 2L), amount = c(10.5, 12.25, 99.99),
                  currency = "USD", status = c("paid", "paid", "refunded"),
                  updated_at = as.POSIXct(c("2024-03-10 01:30:00", "2024-03-10 06:00:00", "2024-03-11 03:00:00"), tz = "UTC"))
  o <- list(...); d[names(o)] <- o; d
}
fx_dim <- function() data.frame(customer_id = 1:2, segment = c("smb", "ent"), valid_from = as.Date("2020-01-01"), valid_to = as.Date(NA), is_current = TRUE)
SCHEMAS <- list(`raw.orders` = c(updated_at = "TIMESTAMP"), `analytics.dim_customer` = c(valid_from = "DATE", valid_to = "DATE"))
