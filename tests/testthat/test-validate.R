# Argument validation that happens in R before anything crosses the bridge:
# dialects (querytest-r#34) and `con`.

dialects <- c("bigquery", "duckdb", "mysql", "postgres", "snowflake", "tsql")

test_that("a known dialect passes, with or without sqlglot settings", {
  expect_silent(check_dialect("postgres", "source_dialect", dialects))
  expect_silent(check_dialect(
    "duckdb, normalization_strategy = case_sensitive", "source_dialect", dialects
  ))
})

test_that("an unknown dialect is an invalid-argument error with a suggestion", {
  err <- expect_error(
    check_dialect("postgresql", "source_dialect", dialects),
    class = "querytest_invalid_argument_error"
  )
  expect_match(conditionMessage(err), "`source_dialect`")
  expect_match(conditionMessage(err), "Did you mean \"postgres\"\\?")
  expect_equal(err$argument, "source_dialect")
  expect_equal(err$dialect, "postgresql")
})

test_that("common aliases suggest the sqlglot name", {
  near <- function(x) {
    conditionMessage(tryCatch(check_dialect(x, "d", dialects), error = identity))
  }
  expect_match(near("pg"), "Did you mean \"postgres\"\\?")
  expect_match(near("PostgreSQL"), "Did you mean \"postgres\"\\?")
  expect_match(near("sqlserver"), "Did you mean \"tsql\"\\?")
  expect_match(near("mssql"), "Did you mean \"tsql\"\\?")
  expect_match(near("Snowflake"), "Did you mean \"snowflake\"\\?")
  expect_match(near("snowflak"), "Did you mean \"snowflake\"\\?")
})

test_that("a far-off dialect gets no misleading suggestion, but points to the list", {
  msg <- conditionMessage(tryCatch(check_dialect("xyzzy", "d", dialects), error = identity))
  expect_no_match(msg, "Did you mean")
  expect_match(msg, "render_mocked")
})

test_that("unknown dialects are classed end to end, not querytest_python_error", {
  skip_if_no_querytest()
  t <- list(t = data.frame(x = 1L))
  expect_error(render_mocked("SELECT 1", list(), "postgresql"),
               "Did you mean \"postgres\"", class = "querytest_invalid_argument_error")
  expect_error(to_sql(analyze("SELECT 1", list(), "duckdb"), target_dialect = "mssql"),
               "Did you mean \"tsql\"", class = "querytest_invalid_argument_error")
  expect_error(run_mocked("SELECT 1", list(), "pg"),
               class = "querytest_invalid_argument_error")
  expect_error(analyze("SELECT * FROM t", t, "sqlserver"),
               class = "querytest_invalid_argument_error")
  plan <- analyze("SELECT * FROM t", t, "duckdb")
  expect_error(translation_gaps(plan, "postgresql"), class = "querytest_invalid_argument_error")
  expect_error(to_sql(plan, "postgresql"), class = "querytest_invalid_argument_error")
})

test_that("the dialect list comes from the installed sqlglot", {
  skip_if_no_querytest()
  d <- sqlglot_dialects()
  expect_true(all(c("duckdb", "postgres", "snowflake", "bigquery", "tsql") %in% d))
  expect_false("" %in% d)
})

test_that("`con` must be a live DBI connection", {
  expect_error(run_mocked("SELECT 1", list(), "duckdb", con = "duckdb"),
               "DBIConnection", class = "querytest_invalid_argument_error")
  expect_error(run_mocked("SELECT 1", list(), "duckdb", con = duckdb::duckdb()),
               class = "querytest_invalid_argument_error")
  con <- DBI::dbConnect(duckdb::duckdb())
  DBI::dbDisconnect(con, shutdown = TRUE)
  expect_error(run_mocked("SELECT 1", list(), "duckdb", con = con),
               "disconnected", class = "querytest_invalid_argument_error")
})
