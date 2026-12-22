# Argument validation that happens in R before anything crosses the bridge:
# dialects (querytest-r#34) and `connection`.

dialects <- c("bigquery", "duckdb", "mysql", "postgres", "snowflake", "tsql")

test_that("a known dialect passes, with or without settings", {
  expect_silent(check_dialect("postgres", "source_dialect", dialects))
  # Settings are checked by the dialect's parser, through the bridge.
  local_mocked_bindings(dialect_settings_error = function(x, call = NULL) NULL)
  expect_silent(check_dialect(
    "duckdb, normalization_strategy = case_sensitive", "source_dialect", dialects
  ))
})

test_that("an unknown dialect is an invalid-argument error with a suggestion", {
  err <- expect_error(
    check_dialect("postgresql", "source_dialect", dialects),
    class = "querytest_invalid_argument_error"
  )
  # querytest-py's wording, with the R list in place of its web page.
  expect_equal(
    conditionMessage(err),
    paste0(
      "`source_dialect` is \"postgresql\", which is not a dialect name querytest ",
      "knows. Did you mean \"postgres\"? The accepted names are listed in ",
      "`?querytest::dialects`."
    )
  )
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
  expect_match(msg, "?querytest::dialects", fixed = TRUE)
})

test_that("an unknown setting passes on the parser's words", {
  local_mocked_bindings(
    dialect_settings_error = function(x, call = NULL) "Unknown setting 'bogus'."
  )
  err <- expect_error(
    check_dialect("duckdb, bogus = 1", "source_dialect", dialects),
    class = "querytest_invalid_argument_error"
  )
  expect_equal(
    conditionMessage(err),
    paste0(
      "`source_dialect` is \"duckdb, bogus = 1\": Unknown setting 'bogus'. ",
      "The settings a dialect name takes are listed in `?querytest::dialects`."
    )
  )
  expect_equal(err$argument, "source_dialect")
  expect_equal(err$dialect, "duckdb, bogus = 1")
})

test_that("an unknown setting is classed end to end", {
  skip_if_no_querytest()
  err <- expect_error(
    render_mocked("SELECT 1 AS x", list(), "duckdb, bogus = 1"),
    class = "querytest_invalid_argument_error"
  )
  expect_match(conditionMessage(err), "Unknown setting 'bogus'", fixed = TRUE)
  expect_error(
    to_sql(analyze("SELECT 1 AS x", list(), "duckdb"), "postgres, normalization_strategy = nope"),
    "`target_dialect` is",
    class = "querytest_invalid_argument_error"
  )
  expect_type(render_mocked("SELECT 1 AS x", list(), "postgres, version = 14"), "character")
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

test_that("`connection` must be a live DBI connection", {
  expect_error(run_mocked("SELECT 1", list(), "duckdb", connection = "duckdb"),
               "DBIConnection", class = "querytest_invalid_argument_error")
  expect_error(run_mocked("SELECT 1", list(), "duckdb", connection = duckdb::duckdb()),
               class = "querytest_invalid_argument_error")
  con <- DBI::dbConnect(duckdb::duckdb())
  DBI::dbDisconnect(con, shutdown = TRUE)
  expect_error(run_mocked("SELECT 1", list(), "duckdb", connection = con),
               "disconnected", class = "querytest_invalid_argument_error")
})

test_that("`con` is an error that names `connection`", {
  # Renamed to match Python querytest (#56): never silently ignored, and
  # not taken for a misspelt argument either.
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  err <- expect_error(
    run_mocked("SELECT 1 AS x", list(), "duckdb", con = con),
    "`con` is now called `connection`, as in Python querytest: write `connection = con`.",
    fixed = TRUE,
    class = "querytest_invalid_argument_error"
  )
  expect_equal(err$argument, "con")
  # Through expect_query_result(), the error is expect_query_result()'s own.
  err <- expect_error(
    expect_query_result("SELECT 1 AS x", list(), data.frame(x = 1), "duckdb", con = con),
    "`connection = con`",
    fixed = TRUE,
    class = "querytest_invalid_argument_error"
  )
  expect_equal(err$argument, "con")
  expect_identical(err$call[[1]], quote(expect_query_result))
})

test_that("`connection` and `params` follow `select_cte` and precede `pretty`, as in Python", {
  args <- names(formals(run_mocked))
  expect_equal(
    args[seq(match("...", args) + 1L, length(args))],
    c("strict", "strict_translation", "select_cte", "connection", "params", "pretty")
  )
})

test_that("`schemas` is a removed argument, by name and as analyze()'s fourth", {
  m <- list(orders = data.frame(amount = "1.5"))
  calls <- list(
    quote(run_mocked("SELECT * FROM orders", m, "duckdb", schemas = list(orders = c(amount = "DECIMAL(12, 2)")))),
    quote(render_mocked("SELECT * FROM orders", m, "duckdb", schemas = NULL)),
    quote(analyze("SELECT * FROM orders", m, "duckdb", schemas = NULL)),
    quote(analyze("SELECT * FROM orders", m, "duckdb", list(orders = c(amount = "INT")))),
    quote(expect_query_result("SELECT * FROM orders", m, m$orders, "duckdb", schemas = NULL))
  )
  for (cl in calls) {
    err <- expect_error(eval(cl), class = "querytest_invalid_argument_error")
    expect_equal(err$argument, "schemas")
    expect_identical(err$call[[1]], cl[[1]])
    msg <- conditionMessage(err)
    # The function called, also when it is expect_query_result(), which
    # passes its `...` on to run_mocked().
    expect_true(startsWith(msg, paste0("`", as.character(cl[[1]]), "()` no longer takes `schemas`: ")))
    expect_match(msg, "mock_table(df, types = list(amount = \"DECIMAL(12, 2)\"))", fixed = TRUE)
    expect_match(msg, "registry[[\"orders\"]]", fixed = TRUE)
  }
  # Never evaluated.
  expect_error(analyze("SELECT 1", list(), "duckdb", schemas = stop("evaluated")), "no longer takes `schemas`")
  expect_error(analyze("SELECT 1", list(), "duckdb", stop("evaluated")), "no longer takes `schemas`")
  # analyze() takes nothing else after `source_dialect`.
  err <- expect_error(analyze("SELECT 1", list(), "duckdb", strict = TRUE),
                      class = "querytest_invalid_argument_error")
  expect_equal(conditionMessage(err), "`analyze()` has no argument `strict`.")
  expect_equal(err$argument, "strict")
})
