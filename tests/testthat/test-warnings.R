# Translation gaps, querytest's own and sqlglot's warnings alike, reach R as
# one classed warning per call (querytest-r#25, #37), instead of going to
# Python's stderr, and strict_translation makes them an error.

tz_sql <- "SELECT EXTRACT(epoch FROM CAST('2024-01-01' AS TIMESTAMPTZ)) AS e"
tz_gap <- "EXTRACT from TIMESTAMPTZ"

# The rewritten query in DuckDB: what render_mocked(..., target_dialect =
# "duckdb") was before the connection decided run_mocked()'s dialect.
duckdb_sql <- function(sql, mocks = list(), source_dialect = "postgres", ...) {
  to_sql(analyze(sql, mocks, source_dialect), "duckdb", ...)
}

# A gap on a mocked table, so run_mocked() can run it on the default
# connection.
seed_sql <- "SELECT RANDOM(42) AS r FROM t"
seed_mocks <- list(t = data.frame(x = 1L))

collect_warnings <- function(expr) {
  ws <- list()
  value <- withCallingHandlers(
    expr,
    warning = function(w) {
      ws[[length(ws) + 1L]] <<- w
      invokeRestart("muffleWarning")
    }
  )
  list(value = value, warnings = ws)
}

test_that("a sqlglot warning becomes a querytest_translation_warning", {
  skip_if_no_querytest()
  w <- expect_warning(duckdb_sql(tz_sql), class = "querytest_translation_warning")
  expect_s3_class(w, "querytest_warning")
  expect_match(conditionMessage(w), tz_gap)
  expect_match(conditionMessage(w), "for duckdb")
  expect_match(conditionMessage(w), "strict_translation = TRUE")
  expect_length(w$gaps, 1)
  expect_match(w$gaps, paste0("^", tz_gap))
  expect_equal(w$dialect, "duckdb")
})

test_that("every gap of a call arrives in one warning", {
  skip_if_no_querytest()
  sql <- paste(
    "SELECT a / b AS r,",
    "EXTRACT(epoch FROM CAST('2024-01-01' AS TIMESTAMPTZ)) AS e,",
    "EXTRACT(epoch FROM CAST('2024-02-01' AS TIMESTAMPTZ)) AS f FROM t"
  )
  got <- collect_warnings(duckdb_sql(sql))
  expect_length(got$warnings, 1)
  w <- got$warnings[[1]]
  expect_s3_class(w, "querytest_translation_warning")
  expect_length(w$gaps, 2)
  expect_true(any(grepl("integer division", w$gaps)))
  expect_true(any(grepl(tz_gap, w$gaps)))
  expect_match(conditionMessage(w), "^2 translation gaps for duckdb")
})

test_that("sqlglot warnings are translation gaps", {
  skip_if_no_querytest()
  plan <- analyze(tz_sql, list(), "postgres")
  expect_match(translation_gaps(plan, "duckdb"), tz_gap)
  expect_equal(translation_gaps(plan), character())
  expect_error(
    run_mocked(tz_sql, list(), "postgres", strict_translation = TRUE),
    tz_gap,
    class = "querytest_unfaithful_translation_error"
  )
})

test_that("the querytest.strict_translation option makes gaps an error", {
  skip_if_no_querytest()
  withr::local_options(querytest.strict_translation = TRUE)
  expect_error(
    run_mocked(seed_sql, seed_mocks, "snowflake"),
    class = "querytest_unfaithful_translation_error"
  )
  # An explicit argument wins over the option.
  expect_warning(
    run_mocked(seed_sql, seed_mocks, "snowflake", strict_translation = FALSE),
    class = "querytest_translation_warning"
  )
})

test_that("sqlglot warnings no longer reach Python's stderr", {
  skip_if_no_querytest()
  out <- reticulate::py_capture_output(
    suppressWarnings(duckdb_sql(tz_sql)),
    type = "stderr"
  )
  expect_equal(out, "")
})

test_that("run_mocked() and to_sql() surface the warning too", {
  skip_if_no_querytest()
  expect_warning(
    out <- run_mocked(seed_sql, seed_mocks, "snowflake"),
    "RANDOM with seed",
    class = "querytest_translation_warning"
  )
  expect_equal(nrow(out), 1)
  plan <- analyze(tz_sql, list(), "postgres")
  expect_warning(to_sql(plan, "duckdb"), class = "querytest_translation_warning")
  expect_no_warning(to_sql(plan))
})

test_that("a select_cte render reports each gap once", {
  skip_if_no_querytest()
  sql <- paste0("WITH x AS (", tz_sql, ") SELECT * FROM x")
  got <- collect_warnings(duckdb_sql(sql, select_cte = "x"))
  expect_length(got$warnings, 1)
  expect_length(got$warnings[[1]]$gaps, 1)
})

test_that("a query sqlglot translates cleanly signals nothing", {
  skip_if_no_querytest()
  expect_no_warning(duckdb_sql("SELECT 1 AS x"))
})

test_that("render_mocked() renders in the source dialect, so it has no gaps", {
  skip_if_no_querytest()
  expect_no_warning(sql <- render_mocked(tz_sql, list(), "postgres"))
  expect_equal(sql, to_sql(analyze(tz_sql, list(), "postgres")))
  # With strict_translation = TRUE there would be nothing to raise on.
  withr::local_options(querytest.strict_translation = TRUE)
  expect_no_error(render_mocked(seed_sql, seed_mocks, "snowflake"))
})

test_that("the warning message reads in the singular and plural", {
  w <- tryCatch(signal_translation_gaps("g1", "duckdb"), warning = identity)
  expect_match(conditionMessage(w), "^1 translation gap for duckdb: a construct that may not keep its meaning")
  w <- tryCatch(signal_translation_gaps(c("g1", "g2"), "duckdb"), warning = identity)
  expect_match(conditionMessage(w), "^2 translation gaps for duckdb: constructs that may not keep their meaning")
  expect_equal(w$gaps, c("g1", "g2"))
  expect_no_warning(signal_translation_gaps(character(), "duckdb"))
})
