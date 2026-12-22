# run_mocked() renders in the dialect of the connection it runs on (see
# docs/adr/0001-the-connection-decides-the-target-dialect.md): DuckDB for no
# connection or a DuckDB one, SQLite for an RSQLite one, and the source
# dialect, untranslated, for any other.

# A DBI connection that is neither DuckDB nor SQLite, and records the SQL it
# is sent.
recording_env <- new.env(parent = asNamespace("DBI"))
methods::setClass("qtRecordingConnection", contains = "DBIConnection",
                  slots = c(log = "environment"), where = recording_env)
methods::setMethod("dbIsValid", "qtRecordingConnection",
                   function(dbObj, ...) TRUE, where = recording_env)
methods::setMethod("dbGetQuery", c("qtRecordingConnection", "character"),
                   function(conn, statement, ...) {
                     conn@log$sql <- c(conn@log$sql, statement)
                     data.frame(ok = TRUE)
                   }, where = recording_env)
recording_con <- function() {
  methods::new("qtRecordingConnection", log = new.env())
}

test_that("render_mocked() and run_mocked() take no target_dialect", {
  expect_false("target_dialect" %in% names(formals(run_mocked)))
  expect_false("target_dialect" %in% names(formals(render_mocked)))
  expect_false("strict_translation" %in% names(formals(render_mocked)))
  expect_true("strict_translation" %in% names(formals(run_mocked)))
  expect_true("target_dialect" %in% names(formals(to_sql)))
  expect_true("target_dialect" %in% names(formals(translation_gaps)))
})

test_that("the connection decides the dialect run_mocked() renders in", {
  duck <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(duck, shutdown = TRUE), add = TRUE)
  expect_equal(run_target("postgres", NULL), "duckdb")
  expect_equal(run_target("postgres", duck), "duckdb")
  expect_null(run_target("postgres", recording_con()))
  expect_null(run_target("duckdb", recording_con()))
  # A source that already is the engine's dialect renders as written,
  # settings included.
  expect_null(run_target("duckdb", NULL))
  expect_null(run_target("duckdb", duck))
  expect_null(run_target("duckdb, normalization_strategy = case_sensitive", duck))
  skip_if_not_installed("RSQLite")
  lite <- DBI::dbConnect(RSQLite::SQLite())
  on.exit(DBI::dbDisconnect(lite), add = TRUE)
  expect_equal(run_target("duckdb", lite), "sqlite")
  expect_null(run_target("sqlite", lite))
})

test_that("with no connection, a query is translated to DuckDB", {
  skip_if_no_querytest()
  # Postgres divides integers as integers; DuckDB's `/` would give 3.5.
  expect_equal(run_mocked("SELECT 7 / 2 AS r", list(), "postgres")$r, 3)
})

test_that("on a DuckDB connection, a query is translated to DuckDB", {
  skip_if_no_querytest()
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  # This was a querytest_dialect_mismatch_error.
  expect_equal(run_mocked("SELECT 7 / 2 AS r", list(), "postgres", connection = con)$r, 3)
  # A DuckDB source with dialect settings is DuckDB: nothing to translate.
  expect_equal(
    nrow(run_mocked("SELECT 1 AS x", list(), "duckdb, normalization_strategy = case_sensitive",
                    connection = con)),
    1
  )
  expect_warning(
    run_mocked("SELECT RANDOM(42) AS r FROM t", list(t = data.frame(x = 1L)), "snowflake",
               connection = con),
    "runs this query on your DuckDB connection, so it translated it from snowflake to duckdb",
    class = "querytest_translation_gap_warning"
  )
})

test_that("on a SQLite connection, a query is translated to SQLite", {
  skip_if_no_querytest()
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite())
  on.exit(DBI::dbDisconnect(con))
  mocks <- list(t = data.frame(a = 7L, b = 2L))
  # DuckDB's `/` is true division; SQLite's divides integers as integers,
  # so untranslated this would be 3.
  expect_equal(run_mocked("SELECT a / b AS r FROM t", mocks, "duckdb", connection = con)$r, 3.5)
  # Values are written for SQLite too: it cannot store NaN.
  expect_error(
    run_mocked("SELECT * FROM t", list(t = data.frame(x = NaN)), "duckdb", connection = con),
    class = "querytest_ambiguous_type_error"
  )
  # Gaps are reported for SQLite, and strict_translation applies to them.
  # (SQLite has no BIT_OR aggregate, so the query then fails to run.)
  bit_or <- "SELECT BIT_OR(a) AS r FROM t"
  w <- expect_warning(
    expect_error(
      run_mocked(bit_or, mocks, "duckdb", connection = con),
      class = "querytest_execution_error"
    ),
    "BITWISE_OR",
    class = "querytest_translation_gap_warning"
  )
  expect_equal(w$dialect, "sqlite")
  expect_match(conditionMessage(w), "runs this query on your SQLite connection, so it translated it from duckdb to sqlite", fixed = TRUE)
  expect_error(
    run_mocked(bit_or, mocks, "duckdb", connection = con, strict_translation = TRUE),
    class = "querytest_unfaithful_translation_error"
  )
  expect_equal(nrow(run_mocked("SELECT a FROM t", mocks, "sqlite", connection = con)), 1)
})

test_that("any other connection gets the source dialect, untranslated", {
  skip_if_no_querytest()
  con <- recording_con()
  mocks <- list(t = data.frame(a = 7L, b = 2L))
  run_mocked("SELECT a / b AS r FROM t", mocks, "postgres", connection = con)
  expect_equal(con@log$sql, render_mocked("SELECT a / b AS r FROM t", mocks, "postgres"))
  # Even a source querytest could translate: the driver does not say what
  # the database speaks.
  expect_no_warning(
    run_mocked("SELECT RANDOM(42) AS r FROM t", mocks, "snowflake", connection = con)
  )
  expect_equal(
    con@log$sql[[2]],
    render_mocked("SELECT RANDOM(42) AS r FROM t", mocks, "snowflake")
  )
})

# Arguments after `source_dialect` (after `select_cte` in to_sql()) are
# named-only, as they are keyword-only in Python querytest.

named_only_error <- function(expr) {
  expect_error(expr, class = "querytest_invalid_argument_error")
}

test_that("an old positional target dialect is a classed error that says what to write", {
  m <- list(t = data.frame(x = 1L))
  err <- named_only_error(render_mocked("SELECT x FROM t", m, "postgres", "duckdb"))
  expect_match(conditionMessage(err), "after `source_dialect` must be named", fixed = TRUE)
  expect_match(conditionMessage(err), "Unnamed: `\"duckdb\"`", fixed = TRUE)
  expect_match(conditionMessage(err), "\n`render_mocked()` no longer takes `target_dialect`", fixed = TRUE)
  expect_match(conditionMessage(err), "to_sql(analyze(sql, mocks, source_dialect), \"duckdb\")", fixed = TRUE)
  expect_equal(err$argument, "...")
  err <- named_only_error(run_mocked("SELECT x FROM t", m, "postgres", "duckdb"))
  expect_match(conditionMessage(err), "`run_mocked()` no longer takes `target_dialect`", fixed = TRUE)
  # A 0.2.0 call that passed NULL for the target, then schemas.
  err <- named_only_error(render_mocked("SELECT x FROM t", m, "duckdb", NULL, list()))
  expect_match(conditionMessage(err), "Unnamed: `NULL`, `list()`", fixed = TRUE)
  expect_no_match(conditionMessage(err), "`schemas`", fixed = TRUE)
})

test_that("target_dialect by name is a classed error, on each function", {
  m <- list(t = data.frame(x = 1L))
  err <- named_only_error(render_mocked("SELECT x FROM t", m, "postgres", target_dialect = "duckdb"))
  expect_match(conditionMessage(err), "^`render_mocked\\(\\)` no longer takes `target_dialect`")
  expect_equal(err$argument, "target_dialect")
  err <- named_only_error(run_mocked("SELECT x FROM t", m, "postgres", target_dialect = "duckdb"))
  expect_match(conditionMessage(err), "^`run_mocked\\(\\)` no longer takes `target_dialect`")
  expect_match(conditionMessage(err), "renders the query for the database it runs on", fixed = TRUE)
  err <- named_only_error(render_mocked("SELECT x FROM t", m, "postgres", strict_translation = TRUE))
  expect_match(conditionMessage(err), "no longer takes `strict_translation`", fixed = TRUE)
})

test_that("target_dialect through expect_query_result() gets run_mocked()'s message, naming expect_query_result()", {
  err <- named_only_error(expect_query_result(
    "SELECT 1 AS x", list(), data.frame(x = 1L), "postgres", target_dialect = "duckdb"
  ))
  expect_equal(
    conditionMessage(err),
    paste0(
      "`expect_query_result()` no longer takes `target_dialect`: it renders ",
      "the query for the database it runs on, DuckDB with no `connection`, ",
      "SQLite for a SQLite `connection`, and `source_dialect` for any other. ",
      "See `?run_mocked`."
    )
  )
  expect_identical(err$call[[1]], quote(expect_query_result))
})

test_that("a misspelt or stray argument is named in the error, and never evaluated", {
  m <- list(t = data.frame(x = 1L))
  err <- named_only_error(run_mocked("SELECT x FROM t", m, "duckdb", selct_cte = "x"))
  expect_match(conditionMessage(err), "has no argument `selct_cte`. Did you mean `select_cte`?", fixed = TRUE)
  expect_equal(err$argument, "selct_cte")
  err <- named_only_error(render_mocked("SELECT x FROM t", m, "duckdb", stop("evaluated")))
  expect_match(conditionMessage(err), "Unnamed: `stop(\"evaluated\")`", fixed = TRUE)
  expect_no_match(conditionMessage(err), "target_dialect")
})

test_that("an argument expect_query_result() does not have is its own error", {
  expect <- function(...) {
    expect_query_result("SELECT 1 AS x", list(), data.frame(x = 1L), "duckdb", ...)
  }
  err <- named_only_error(expect(selct_cte = "x"))
  expect_equal(
    conditionMessage(err),
    paste0(
      "`expect_query_result()` has no argument `selct_cte`. Did you mean ",
      "`select_cte`? By name, it takes `strict`, `strict_translation`, ",
      "`select_cte`, `connection`, `params`, `pretty`, `ignore_row_order`, ",
      "`ignore_col_order`."
    )
  )
  expect_equal(err$argument, "selct_cte")
  expect_identical(err$call[[1]], quote(expect_query_result))
  # Its own arguments are suggested too.
  err <- named_only_error(expect(ignore_roworder = TRUE))
  expect_match(conditionMessage(err), "Did you mean `ignore_row_order`?", fixed = TRUE)
  err <- named_only_error(expect(zzzzzzzz = TRUE))
  expect_no_match(conditionMessage(err), "Did you mean")
})

test_that("to_sql() takes pretty by name only", {
  skip_if_no_querytest()
  plan <- analyze("SELECT x FROM t", list(t = data.frame(x = 1L)), "duckdb")
  err <- named_only_error(to_sql(plan, "duckdb", NULL, TRUE))
  expect_match(conditionMessage(err), "Arguments of `to_sql()` after `select_cte` must be named: `pretty`", fixed = TRUE)
  err <- named_only_error(to_sql(plan, "duckdb", NULL, prety = TRUE))
  expect_match(conditionMessage(err), "Did you mean `pretty`?", fixed = TRUE)
  expect_match(to_sql(plan, "duckdb", NULL, pretty = TRUE), "\n", fixed = TRUE)
})

test_that("every argument after the dots still works by name", {
  skip_if_no_querytest()
  m <- list(t = mock_table(data.frame(x = 1L), types = list(x = "BIGINT")), u = data.frame(y = 1L))
  sql <- "WITH c AS (SELECT x FROM t) SELECT * FROM c"
  out <- run_mocked(
    sql, m, "duckdb",
    strict = FALSE, strict_translation = TRUE,
    select_cte = "c", pretty = TRUE, connection = NULL, params = NULL
  )
  expect_equal(nrow(out), 1)
  rendered <- render_mocked(
    sql, m, "duckdb",
    strict = FALSE, select_cte = "c", pretty = TRUE
  )
  expect_match(rendered, "CAST(1 AS BIGINT)", fixed = TRUE)
  # The option defaults still apply to the named-only arguments.
  withr::local_options(querytest.strict = FALSE, querytest.source_dialect = "duckdb")
  expect_type(render_mocked(sql, m), "character")
})
