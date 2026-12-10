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
#' * `querytest.strict_translation`: the default `strict_translation` of
#'   [run_mocked()] and [expect_query_result()], `FALSE` by default. With
#'   `FALSE`, translation gaps are reported as one
#'   `querytest_translation_gap_warning` per call; with `TRUE` they are an
#'   error.
#' * `querytest.connection`: configures the default in-memory database that
#'   [run_mocked()] opens when `connection = NULL`. A function of no arguments that
#'   returns a **DuckDB** connection. It is called once per `run_mocked()`
#'   call and the connection is disconnected afterwards, so every call stays
#'   hermetic. Everything else about `connection = NULL` is unchanged:
#'   the query is still rendered for DuckDB, and every table the query
#'   reads must still be mocked. To query real tables, pass `connection`
#'   instead. (It was called `querytest.con`; that name is now an error that
#'   says so.)
#'   Without this option, the default connection keeps DuckDB's downloaded
#'   extensions where a plain `duckdb::duckdb()` would (see
#'   `?duckdb::duckdb_storage`), but without duckdb's storage notice or its
#'   offer to create `~/.duckdb`. The example below leaves DuckDB's session
#'   time zone alone: pinning it with `SET TimeZone = 'UTC'` makes every
#'   call load the ICU extension, and fail where it cannot be downloaded. See
#'   "Timestamps and time zones" in [render_mocked()].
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
#'   querytest.connection = function() {
#'     # 64-bit integers come back as bit64::integer64 (this needs bit64).
#'     # `shared_home = FALSE` (duckdb 1.5.5 or later) keeps downloaded
#'     # extensions in a per-session temporary directory, without duckdb's
#'     # storage notice; `shared_home = TRUE` keeps them in ~/.duckdb. DuckDB
#'     # downloads and loads an extension such as ICU when a query needs it.
#'     DBI::dbConnect(duckdb::duckdb(shared_home = FALSE, bigint = "integer64"))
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

# The connection `run_mocked(connection = NULL)` runs on: a fresh in-memory
# DuckDB database, or whatever the `querytest.connection` factory returns.
default_con <- function(call = NULL) {
  factory <- getOption("querytest.connection")
  if (is.null(factory)) {
    return(DBI::dbConnect(default_duckdb_driver()))
  }
  if (!is.function(factory)) {
    qt_abort(
      "querytest_invalid_argument_error",
      paste0(
        "`options(querytest.connection = )` must be a function of no ",
        "arguments that returns a DuckDB connection, not ",
        describe_obj(factory), "."
      ),
      call = call,
      argument = "querytest.connection"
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
        "The `querytest.connection` option configures the default in-memory ",
        "DuckDB database, so it must return a DuckDB connection, not ",
        describe_obj(con), ". To run on another database, pass `connection`."
      ),
      call = call,
      argument = "querytest.connection"
    )
  }
  con
}

# The driver behind the default connection (querytest-r#44). Since 1.5.5,
# `duckdb()` decides afresh on every call where downloaded extensions and
# secrets go: the `duckdb.home` option or `DUCKDB_R_HOME` variable, then an
# existing `~/.duckdb`, then a per-session directory below `tempdir()`. When it
# makes that decision itself it prints an eight-line notice, up to 60 times a
# session, and an interactive session is first asked whether to create
# `~/.duckdb`. Neither comes from anything the user asked querytest to do.
#
# So querytest asks duckdb where it would put them, with
# `duckdb_storage_status()`, which has no side effects, and passes those two
# directories as `config`. duckdb honours a configured directory without
# resolving, prompting or announcing anything. The directories are the ones a
# plain `duckdb()` uses when nobody answers "yes" to the prompt: an existing
# `~/.duckdb` or a location the user configured is still used, so an ICU or
# JSON extension installed there is still found, and `~/.duckdb` is never
# created.
#
# Passing `shared_home` would silence the notice as well, but it forces the
# temporary directory over `~/.duckdb` and `duckdb.home` when `FALSE`, and it
# also silences the notice for the rest of the session in the user's own
# `duckdb()` calls.
#
# duckdb 1.5.4.3 reports, and uses, its directories the same way (its notice is
# shorter). Before that, `duckdb_storage_status()` is absent or can disagree
# with what `duckdb()` does, so those versions get a plain `duckdb()`.
default_duckdb_driver <- function() {
  if (utils::packageVersion("duckdb") < "1.5.4.3") {
    return(duckdb::duckdb())
  }
  status <- duckdb::duckdb_storage_status()
  duckdb::duckdb(config = list(
    extension_directory = status$directory[status$kind == "extensions"],
    secret_directory = status$directory[status$kind == "stored_secrets"]
  ))
}
