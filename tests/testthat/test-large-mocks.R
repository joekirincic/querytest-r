# Mocks are meant to be small (#41): a mock of 100,000 rows or more warns, and
# a SQLite target takes at most 500 rows in one mock. Both come from
# querytest-py; R gives them classes.

test_that("Python's MockTooLargeError has an R class", {
  expect_equal(
    python_condition_classes("MockTooLargeError"),
    "querytest_mock_too_large_error"
  )
})

test_that("warnings Python reports are signalled with a class", {
  reported <- list(list(class = "LargeMockWarning", message = "mock table 't' has 100,000 rows."))
  w <- tryCatch(signal_python_warnings(reported), warning = function(cnd) cnd)
  expect_s3_class(w, c("querytest_large_mock_warning", "querytest_warning"), exact = FALSE)
  expect_equal(conditionMessage(w), "mock table 't' has 100,000 rows.")
  expect_equal(w$python_class, "LargeMockWarning")

  expect_no_warning(signal_python_warnings(NULL))
  expect_no_warning(signal_python_warnings(list()))
})

test_that("a SQLite mock over 500 rows is a classed error naming the mock", {
  skip_if_no_querytest()
  sql <- "SELECT COUNT(*) AS n FROM orders"
  err <- tryCatch(
    render_mocked(sql, list(orders = data.frame(id = 1:501)), "sqlite"),
    error = function(cnd) cnd
  )
  expect_s3_class(err, c("querytest_mock_too_large_error", "querytest_error"), exact = FALSE)
  expect_match(conditionMessage(err), "'orders'", fixed = TRUE)
  expect_match(conditionMessage(err), "501 rows", fixed = TRUE)

  expect_match(
    render_mocked(sql, list(orders = data.frame(id = 1:500)), "sqlite"),
    "UNION ALL"
  )
  # The limit is SQLite's: any other target takes the same mock.
  expect_no_error(render_mocked(sql, list(orders = data.frame(id = 1:501)), "duckdb"))
})

test_that("a mock of 100,000 rows warns once, with a class", {
  skip_if_no_querytest()
  mocks <- list(orders = data.frame(id = seq_len(1e5)))
  caught <- list()
  sql <- withCallingHandlers(
    render_mocked("SELECT COUNT(*) AS n FROM orders", mocks, "duckdb"),
    warning = function(cnd) {
      caught[[length(caught) + 1L]] <<- cnd
      invokeRestart("muffleWarning")
    }
  )
  expect_length(caught, 1L)
  expect_s3_class(
    caught[[1]], c("querytest_large_mock_warning", "querytest_warning"),
    exact = FALSE
  )
  expect_match(conditionMessage(caught[[1]]), "'orders' has 100,000 rows", fixed = TRUE)
  # It is a warning: the SQL is still rendered.
  expect_match(sql, "__qt_mock__orders", fixed = TRUE)
})

test_that("a mock just under 100,000 rows does not warn", {
  skip_if_no_querytest()
  mocks <- list(orders = data.frame(id = seq_len(1e5 - 1)))
  expect_no_warning(render_mocked("SELECT COUNT(*) AS n FROM orders", mocks, "duckdb"))
})
