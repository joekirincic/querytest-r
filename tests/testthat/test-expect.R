# expect_query_result() (querytest-r#28).

orders <- data.frame(
  id = 1:3,
  status = c("paid", "paid", "refunded"),
  amount = c(10L, 15L, 7L)
)
# The failure an expectation signals, caught before testthat reports it.
failure_of <- function(expr) {
  f <- tryCatch({
    expr
    NULL
  }, expectation_failure = identity)
  expect_s3_class(f, "expectation_failure")
  f
}

by_status <- "SELECT status, SUM(amount) AS total, COUNT(*) AS n FROM orders GROUP BY status ORDER BY status"

test_that("matching rows pass, ignoring container, row names and int vs double", {
  skip_if_no_querytest()
  expected <- tibble::tibble(status = c("paid", "refunded"), total = c(25L, 7L), n = c(2L, 1L))
  expect_success(out <- expect_query_result(by_status, list(orders = orders), expected, "postgres"))
  expect_equal(nrow(out), 2)
  expect_success(expect_query_result(
    by_status, list(orders = orders),
    data.frame(status = c("paid", "refunded"), total = c(25, 7), n = c(2, 1), row.names = c("a", "b")),
    "postgres"
  ))
})

test_that("a wrong value fails with the diff and the SQL that ran", {
  skip_if_no_querytest()
  expected <- data.frame(status = c("paid", "refunded"), total = c(26, 7), n = c(2, 1))
  failure <- failure_of(
    expect_query_result(by_status, list(orders = orders), expected, "postgres")
  )
  msg <- conditionMessage(failure)
  expect_match(msg, "differ from `expected`")
  expect_match(msg, "actual$total", fixed = TRUE)
  expect_match(msg, "The rewritten SQL that ran:")
  expect_match(msg, "__qt_mock__orders")
  expect_no_match(msg, "different order")
})

test_that("rows in the wrong order fail, and say so, unless order is ignored", {
  skip_if_no_querytest()
  expected <- data.frame(status = c("refunded", "paid"), total = c(7, 25), n = c(1, 2))
  failure <- failure_of(
    expect_query_result(by_status, list(orders = orders), expected, "postgres")
  )
  expect_match(conditionMessage(failure), "same rows in a different order")
  expect_match(conditionMessage(failure), "ORDER BY")
  expect_match(conditionMessage(failure), "ignore_row_order = TRUE", fixed = TRUE)
  expect_success(expect_query_result(
    by_status, list(orders = orders), expected, "postgres",
    ignore_row_order = TRUE
  ))
})

test_that("date-times compare as instants, whatever their time zone label", {
  skip_if_no_querytest()
  ev <- data.frame(ts = as.POSIXct("2024-01-01 12:00:00", tz = "UTC"))
  expected <- data.frame(ts = as.POSIXct("2024-01-01 07:00:00", tz = "America/New_York"))
  expect_success(expect_query_result(
    "SELECT ts FROM ev", list(ev = ev), expected, "duckdb",
    schemas = list(ev = c(ts = "TIMESTAMP"))
  ))
  # A different instant still fails.
  expect_failure(expect_query_result(
    "SELECT ts FROM ev", list(ev = ev),
    data.frame(ts = as.POSIXct("2024-01-01 12:00:00", tz = "America/New_York")),
    "duckdb", schemas = list(ev = c(ts = "TIMESTAMP"))
  ))
})

test_that("column names and other types still count", {
  skip_if_no_querytest()
  expect_failure(expect_query_result(
    "SELECT 1 AS a, 2 AS b", list(), data.frame(b = 2L, a = 1L), "duckdb"
  ))
  expect_failure(expect_query_result(
    "SELECT '1' AS a", list(), data.frame(a = 1L), "duckdb"
  ))
})

test_that("strict is on by default, and ... reaches run_mocked()", {
  skip_if_no_querytest()
  expect_error(
    expect_query_result(by_status, list(orders = orders, ordres = orders),
                        data.frame(), "postgres"),
    class = "querytest_unmocked_table_error"
  )
  expect_success(expect_query_result(
    "WITH paid AS (SELECT * FROM orders WHERE status = 'paid') SELECT COUNT(*) AS n FROM paid",
    list(orders = orders, unused = orders),
    data.frame(id = 1:2, status = "paid", amount = c(10L, 15L)),
    "duckdb",
    select_cte = "paid",
    strict = FALSE
  ))
})

test_that("the source_dialect option makes the call three arguments", {
  skip_if_no_querytest()
  withr::local_options(querytest.source_dialect = "postgres")
  expect_success(expect_query_result(
    "SELECT COUNT(*) AS n FROM orders", list(orders = orders), data.frame(n = 3L)
  ))
})

test_that("a long rewritten query is cut in the failure message", {
  skip_if_no_querytest()
  big <- data.frame(x = 1:40)
  failure <- failure_of(
    expect_query_result("SELECT COUNT(*) AS n FROM t", list(t = big), data.frame(n = 0L), "duckdb")
  )
  expect_match(conditionMessage(failure), "more lines: see `render_mocked(..., pretty = TRUE)`", fixed = TRUE)
  # A translated query points to the SQL in the dialect that ran.
  failure <- failure_of(
    expect_query_result("SELECT COUNT(*) AS n FROM t", list(t = big), data.frame(n = 0L), "postgres")
  )
  expect_match(
    conditionMessage(failure),
    "more lines: see `to_sql(analyze(...), \"duckdb\", pretty = TRUE)`",
    fixed = TRUE
  )
})

test_that("the failure message shows the SQL in the dialect of `connection`", {
  skip_if_no_querytest()
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  failure <- failure_of(
    expect_query_result("SELECT 7 / 2 AS r", list(), data.frame(r = 0), "postgres", connection = con)
  )
  expect_match(conditionMessage(failure), "7 // 2", fixed = TRUE)
})

test_that("a string where `expected` goes is a classed error with a hint", {
  err <- expect_error(
    expect_query_result("SELECT 1", list(), "postgres"),
    class = "querytest_invalid_argument_error"
  )
  expect_match(conditionMessage(err), "source_dialect = \"postgres\"", fixed = TRUE)
  expect_error(
    expect_query_result("SELECT 1", list(), data.frame(), "duckdb", "oops"),
    "must be named",
    class = "querytest_invalid_argument_error"
  )
})

test_that("without testthat it is a classed error", {
  local_mocked_bindings(has_namespace = function(pkg) pkg != "testthat")
  expect_error(
    expect_query_result("SELECT 1", list(), data.frame(), "duckdb"),
    "needs the `testthat` package",
    class = "querytest_dependency_error"
  )
})

test_that("rows are compared without their container or time zone label", {
  x <- comparable_rows(tibble::tibble(
    a = 2:1,
    t = as.POSIXlt("2024-01-01 07:00:00", tz = "America/New_York")
  ))
  expect_identical(class(x), "data.frame")
  expect_identical(attr(x$t, "tzone"), "UTC")
  expect_equal(sort_rows(x)$a, 1:2)
  expect_length(compare_rows(data.frame(a = 1:2), data.frame(a = c(1, 2))), 0)
})

test_that("columns in another order fail, and say so, unless order is ignored", {
  skip_if_no_querytest()
  # As dplyr::summarise() might build it: the grouping column last.
  expected <- data.frame(total = c(25, 7), n = c(2, 1), status = c("paid", "refunded"))
  failure <- failure_of(
    expect_query_result(by_status, list(orders = orders), expected, "postgres")
  )
  msg <- conditionMessage(failure)
  expect_match(msg, "same columns in a different order")
  expect_match(msg, "ignore_col_order = TRUE", fixed = TRUE)
  expect_no_match(msg, "same rows in a different order")
  expect_success(out <- expect_query_result(
    by_status, list(orders = orders), expected, "postgres",
    ignore_col_order = TRUE
  ))
  # The query's own result comes back, in the query's order.
  expect_equal(names(out), c("status", "total", "n"))
})

test_that("ignore_col_order still needs the same column names and values", {
  skip_if_no_querytest()
  renamed <- data.frame(n = c(2, 1), status = c("paid", "refunded"), sum = c(25, 7))
  failure <- failure_of(expect_query_result(
    by_status, list(orders = orders), renamed, "postgres",
    ignore_col_order = TRUE
  ))
  expect_match(conditionMessage(failure), "names(actual)", fixed = TRUE)
  wrong <- data.frame(n = c(2, 1), status = c("paid", "refunded"), total = c(25, 8))
  failure <- failure_of(expect_query_result(
    by_status, list(orders = orders), wrong, "postgres",
    ignore_col_order = TRUE
  ))
  expect_match(conditionMessage(failure), "actual$total", fixed = TRUE)
  expect_no_match(conditionMessage(failure), "different order")
})

test_that("rows and columns can both be out of order", {
  skip_if_no_querytest()
  expected <- data.frame(n = c(1, 2), status = c("refunded", "paid"), total = c(7, 25))
  failure <- failure_of(
    expect_query_result(by_status, list(orders = orders), expected, "postgres")
  )
  expect_match(conditionMessage(failure), "same columns in a different order")
  expect_match(conditionMessage(failure), "same rows in a different order")
  failure <- failure_of(expect_query_result(
    by_status, list(orders = orders), expected, "postgres",
    ignore_row_order = TRUE
  ))
  expect_match(conditionMessage(failure), "same columns in a different order")
  expect_no_match(conditionMessage(failure), "same rows in a different order")
  expect_success(expect_query_result(
    by_status, list(orders = orders), expected, "postgres",
    ignore_row_order = TRUE, ignore_col_order = TRUE
  ))
})

test_that("duplicate column names are matched in turn", {
  # jarl-ignore duplicated_arguments: the duplicate names are what is tested
  x <- data.frame(a = 1, b = 2, a = 3, check.names = FALSE)
  # jarl-ignore duplicated_arguments: the duplicate names are what is tested
  like <- data.frame(b = 0, a = 0, a = 0, check.names = FALSE)
  out <- order_cols_like(x, like)
  expect_equal(names(out), c("b", "a", "a"))
  expect_equal(unname(unlist(out)), c(2, 1, 3))
  # Different names: left as they are, for the comparison to report.
  expect_identical(order_cols_like(x, data.frame(z = 1)), x)
})

test_that("ignore_col_order must be TRUE or FALSE", {
  skip_if_no_querytest()
  expect_error(
    expect_query_result(by_status, list(orders = orders), data.frame(), "postgres",
                        ignore_col_order = "yes"),
    class = "querytest_invalid_argument_error"
  )
})
