# sqlglot's own translation warnings reach R as classed warnings
# (querytest-r#37), instead of going to Python's stderr.

tz_sql <- "SELECT EXTRACT(epoch FROM CAST('2024-01-01' AS TIMESTAMPTZ)) AS e"

test_that("a sqlglot warning becomes one querytest_translation_warning", {
  skip_if_no_querytest()
  w <- expect_warning(
    render_mocked(tz_sql, list(), "postgres", "duckdb"),
    class = "querytest_translation_warning"
  )
  expect_s3_class(w, "querytest_warning")
  expect_match(conditionMessage(w), "EXTRACT from TIMESTAMPTZ")
  expect_match(conditionMessage(w), "duckdb")
  expect_match(w$sqlglot_message, "^EXTRACT from TIMESTAMPTZ")
})

test_that("each distinct sqlglot warning is signalled once per call", {
  skip_if_no_querytest()
  sql <- paste(tz_sql, ", EXTRACT(epoch FROM CAST('2024-02-01' AS TIMESTAMPTZ)) AS f")
  ws <- list()
  withCallingHandlers(
    render_mocked(sql, list(), "postgres", "duckdb"),
    querytest_translation_warning = function(w) {
      ws[[length(ws) + 1L]] <<- w
      invokeRestart("muffleWarning")
    }
  )
  expect_length(ws, 1)
})

test_that("sqlglot warnings no longer reach Python's stderr", {
  skip_if_no_querytest()
  out <- reticulate::py_capture_output(
    suppressWarnings(render_mocked(tz_sql, list(), "postgres", "duckdb")),
    type = "stderr"
  )
  expect_equal(out, "")
})

test_that("run_mocked() and to_sql() surface the warning too", {
  skip_if_no_querytest()
  expect_warning(
    out <- run_mocked("SELECT RANDOM(42) AS r FROM t", list(t = data.frame(x = 1L)), "snowflake"),
    "RANDOM with seed",
    class = "querytest_translation_warning"
  )
  expect_equal(nrow(out), 1)
  plan <- analyze(tz_sql, list(), "postgres")
  expect_warning(to_sql(plan, "duckdb"), class = "querytest_translation_warning")
  expect_no_warning(to_sql(plan))
})

test_that("a query sqlglot translates cleanly signals nothing", {
  skip_if_no_querytest()
  expect_no_warning(render_mocked("SELECT 1 AS x", list(), "postgres", "duckdb"))
})
