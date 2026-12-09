# Project-level defaults (querytest-r#25). Each option is read in the
# argument's default expression, so an explicit argument always wins, then
# the option, then the built-in default. Argument names still mirror
# querytest-py; only where a default comes from has moved.

#' Options for project-level defaults
#'
#' Set these once for a project, for example in `tests/testthat/setup.R` or
#' a `.Rprofile`, instead of repeating the same arguments on every call. An
#' argument you pass always wins over its option.
#'
#' * `querytest.source_dialect`: the default `source_dialect` for
#'   [analyze()], [render_mocked()], [run_mocked()] and
#'   [expect_query_result()]. Unset by default, so you must pass
#'   `source_dialect` or set this; querytest never guesses a dialect.
#' * `querytest.strict`: the default `strict`. **`TRUE` by default**: a mock
#'   key that matches no table, or a `schemas` key that matches no mock, is an
#'   error. If you share one fixture list across queries, so that keys go
#'   unused by design, set `options(querytest.strict = FALSE)` or pass
#'   `strict = FALSE` on those calls.
#' * `querytest.strict_translation`: the default `strict_translation`,
#'   `FALSE` by default. With `FALSE`, translation gaps are reported as one
#'   `querytest_translation_warning` per call; with `TRUE` they are an error.
#' * `querytest.con`: configures the default in-memory database that
#'   [run_mocked()] opens when `con = NULL`. A function of no arguments that
#'   returns a **DuckDB** connection. It is called once per `run_mocked()`
#'   call and the connection is disconnected afterwards, so every call stays
#'   hermetic. Everything else about `con = NULL` is unchanged:
#'   `target_dialect` still defaults to `"duckdb"`, and every table the query
#'   reads must still be mocked. To query real tables, pass `con` instead.
#' * `querytest.envname`: the name of the virtual environment
#'   [install_querytest()] creates and later sessions use. `"r-querytest"` by
#'   default.
#'
#' @section Differences from Python querytest:
#' querytest's arguments have the same names and, apart from `strict`, the
#' same built-in defaults as in Python. `strict` defaults to `TRUE` in R,
#' where Python's default is `False`: in R nothing you pass may go unused.
#'
#' @examples
#' \dontrun{
#' # tests/testthat/setup.R
#' options(
#'   querytest.source_dialect = "postgres",
#'   # 64-bit integers come back as bit64::integer64, and ICU-backed time
#'   # zone functions are available. ICU's session time zone is the
#'   # machine's, so pin it: results then do not depend on where tests run.
#'   querytest.con = function() {
#'     con <- DBI::dbConnect(duckdb::duckdb(bigint = "integer64"))
#'     DBI::dbExecute(con, "LOAD icu")
#'     DBI::dbExecute(con, "SET TimeZone = 'UTC'")
#'     con
#'   }
#' )
#' }
#' @name querytest_options
#' @family querytest API
NULL

# `source_dialect` defaults to the option, which is unset by default.
check_source_dialect <- function(source_dialect, call = NULL) {
  if (is.null(source_dialect)) {
    qt_abort(
      "querytest_invalid_argument_error",
      paste0(
        "`source_dialect` is required: pass the dialect `sql` is written in, ",
        "or set it once for the project with ",
        "`options(querytest.source_dialect = \"postgres\")`."
      ),
      call = call,
      argument = "source_dialect"
    )
  }
  check_string(source_dialect, "source_dialect", call)
}

# The connection `run_mocked(con = NULL)` runs on: a fresh in-memory DuckDB
# database, or whatever the `querytest.con` factory returns.
default_con <- function(call = NULL) {
  factory <- getOption("querytest.con")
  if (is.null(factory)) {
    return(DBI::dbConnect(duckdb::duckdb()))
  }
  if (!is.function(factory)) {
    qt_abort(
      "querytest_invalid_argument_error",
      paste0(
        "`options(querytest.con = )` must be a function of no arguments that ",
        "returns a DuckDB connection, not ", describe_obj(factory), "."
      ),
      call = call,
      argument = "querytest.con"
    )
  }
  con <- factory()
  if (!inherits(con, "duckdb_connection")) {
    if (inherits(con, "DBIConnection")) {
      try(DBI::dbDisconnect(con), silent = TRUE)
    }
    qt_abort(
      "querytest_invalid_argument_error",
      paste0(
        "The `querytest.con` option configures the default in-memory DuckDB ",
        "database, so it must return a DuckDB connection, not ",
        describe_obj(con), ". To run on another database, pass `con`."
      ),
      call = call,
      argument = "querytest.con"
    )
  }
  con
}
