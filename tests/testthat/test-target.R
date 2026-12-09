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
  expect_equal(run_mocked("SELECT 7 / 2 AS r", list(), "postgres", con = con)$r, 3)
  # A DuckDB source with dialect settings is DuckDB: nothing to translate.
  expect_equal(
    nrow(run_mocked("SELECT 1 AS x", list(), "duckdb, normalization_strategy = case_sensitive",
                    con = con)),
    1
  )
  expect_warning(
    run_mocked("SELECT RANDOM(42) AS r FROM t", list(t = data.frame(x = 1L)), "snowflake",
               con = con),
    "for duckdb",
    class = "querytest_translation_warning"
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
  expect_equal(run_mocked("SELECT a / b AS r FROM t", mocks, "duckdb", con = con)$r, 3.5)
  # Values are written for SQLite too: it cannot store NaN.
  expect_error(
    run_mocked("SELECT * FROM t", list(t = data.frame(x = NaN)), "duckdb", con = con),
    class = "querytest_ambiguous_type_error"
  )
  # Gaps are reported for SQLite, and strict_translation applies to them.
  # (SQLite has no BIT_OR aggregate, so the query then fails to run.)
  bit_or <- "SELECT BIT_OR(a) AS r FROM t"
  w <- expect_warning(
    expect_error(
      run_mocked(bit_or, mocks, "duckdb", con = con),
      class = "querytest_execution_error"
    ),
    "BITWISE_OR",
    class = "querytest_translation_warning"
  )
  expect_equal(w$dialect, "sqlite")
  expect_error(
    run_mocked(bit_or, mocks, "duckdb", con = con, strict_translation = TRUE),
    class = "querytest_unfaithful_translation_error"
  )
  expect_equal(nrow(run_mocked("SELECT a FROM t", mocks, "sqlite", con = con)), 1)
})

test_that("any other connection gets the source dialect, untranslated", {
  skip_if_no_querytest()
  con <- recording_con()
  mocks <- list(t = data.frame(a = 7L, b = 2L))
  run_mocked("SELECT a / b AS r FROM t", mocks, "postgres", con = con)
  expect_equal(con@log$sql, render_mocked("SELECT a / b AS r FROM t", mocks, "postgres"))
  # Even a source querytest could translate: the driver does not say what
  # the database speaks.
  expect_no_warning(
    run_mocked("SELECT RANDOM(42) AS r FROM t", mocks, "snowflake", con = con)
  )
  expect_equal(
    con@log$sql[[2]],
    render_mocked("SELECT RANDOM(42) AS r FROM t", mocks, "snowflake")
  )
})
