# The user-facing API. Function and argument names mirror querytest-py 1:1
# (querytest-r#5, #56).

#' Rewrite a query so its mocked tables become CTEs
#'
#' Replaces every real-table reference in `sql` that matches a key in `mocks`
#' with an injected CTE built from that mock's rows, and returns the rewritten
#' statement. The result is self-contained: no temp tables, no schema setup,
#' no database state to clean up. Tables you leave unmocked are *passthrough*
#' tables: they are left alone and resolve against whatever connection
#' eventually runs the SQL.
#'
#' The rewritten query is in `source_dialect`: `render_mocked()` rewrites, it
#' does not translate. To rewrite *and* execute in one step, see
#' [run_mocked()], which renders for the database it runs on. To see what the
#' rewrite matched without rendering it, see [analyze()]. To render the
#' rewritten query in another dialect, use [to_sql()] on a plan from
#' [analyze()]: `to_sql(analyze(sql, mocks, "postgres"), "duckdb")`.
#'
#' @section Mocks and types:
#' One rule: **a column's SQL type comes from its values.** Where there are
#' no values to read it from (a zero-row mock, or a column that is entirely
#' `NA`), or where a bare literal would not carry it (doubles, dates,
#' date-times, 64-bit integers), the type comes from the column's R class
#' instead. A type given with [mock_table()] always wins over both.
#'
#' Columns with values become bare literals:
#'
#' * integer becomes an integer literal. In R, `1` is a double, which is a
#'   `DOUBLE` (below): write `1L` (or `1:3`) for an integer column, or pin the
#'   type with [mock_table()].
#' * character and factor (its labels) become strings; logical becomes
#'   `TRUE`/`FALSE`; `NA` of every type becomes `NULL`.
#'
#' Columns typed from their class:
#'
#' | R class | SQL type |
#' | --- | --- |
#' | `Date` | `DATE` |
#' | `POSIXct`, `POSIXlt` | `TIMESTAMP` |
#' | `integer64` (bit64) | `BIGINT` |
#' | double | `DOUBLE` |
#' | integer, zero rows or all `NA` | `INT` |
#' | character or factor, zero rows or all `NA` | `VARCHAR` |
#' | logical, zero rows | `BOOLEAN` |
#'
#' So an empty mock needs no types: `orders[0, ]` will do. A double is a
#' `DOUBLE` with or without values, as a Python `float` is in querytest-py: a
#' bare decimal literal such as `0.1` would be a `DECIMAL` in DuckDB, so
#' arithmetic on it would be decimal arithmetic.
#'
#' The one column that must be given a type is an **entirely `NA` logical
#' column** (a bare `NA`), because its class is usually not what you meant.
#' Type the `NA` instead (`NA_integer_`, `NA_character_`, `as.Date(NA)`, ...)
#' or give the column's type with [mock_table()].
#'
#' [mock_table()] is also for a type that no R class has, such as an exact
#' `DECIMAL(12, 2)` or a `TIMESTAMPTZ`. Wrap only the mocks that need it:
#'
#' ```r
#' mocks = list(
#'   customers = customers,
#'   orders = mock_table(orders, types = list(amount = "DECIMAL(12, 2)"))
#' )
#' ```
#'
#' `NaN`, `Inf` and `-Inf` round-trip, with or without a type given,
#' except that SQLite cannot store `NaN` (a `querytest_ambiguous_type_error`
#' when rendering for SQLite). Any other column class (list-columns,
#' `difftime`, `hms`, ...) is rejected: convert it first.
#'
#' @section 64-bit integers:
#' An `integer64` column (from the bit64 package) is sent exactly and typed
#' `BIGINT`, so ids beyond `2^53` survive. A double column is not treated
#' specially, however large its whole numbers: `3000000000` is a `DOUBLE`,
#' so `CAST(id AS VARCHAR)` gives `"3000000000.0"`. Use `bit64::as.integer64()`
#' or a `BIGINT` type in [mock_table()] for ids.
#'
#' Results come back as the DBI driver returns them. The default DuckDB
#' connection of [run_mocked()] returns `BIGINT` values (including
#' `COUNT(*)`) as doubles, which are exact only up to `2^53`; see that
#' function for an exact connection.
#'
#' @section Timestamps and time zones:
#' A `POSIXct` is an instant, and **SQL sees it on the UTC clock**: it is
#' written as UTC with a `+00:00` offset, to microsecond precision, whatever
#' its `tzone` attribute and whatever the machine's time zone. So the
#' rendered SQL is the same on every machine, and values come back from
#' DuckDB as the same instant you put in.
#'
#' A `TIMESTAMP` column (the inferred type) holds that UTC wall clock: a New
#' York `2024-01-31 23:30` is `2024-02-01 04:30` in SQL, and falls in
#' February for `DATE_TRUNC('month', ...)`. When the wall clock matters,
#' build the timestamps in UTC: `as.POSIXct("2024-01-31 23:30", tz = "UTC")`.
#'
#' querytest-py types the same instant, an aware Python `datetime`, as a
#' `TIMESTAMPTZ` instead. DuckDB's R driver returns a `TIMESTAMP` as a
#' `POSIXct` labelled UTC, the instant you put in, while its Python driver
#' returns one without a time zone; each package picks the type that
#' round-trips (see `docs/adr/0004-datetime-mock-types-differ-from-python.md`
#' in the source repository). A type given with `mock_table()` wins in either.
#'
#' `TIMESTAMP` is read in the source dialect. In BigQuery, Databricks, Spark,
#' MySQL and StarRocks it names an instant, so there a `POSIXct` column is a
#' `TIMESTAMPTZ` on DuckDB. For a plain `TIMESTAMP`, give the column
#' `querytest_type("TIMESTAMP")` with [mock_table()].
#'
#' A date-time with **no time zone** is the trap.
#' `as.POSIXct("2024-01-31 21:00:00")`, with no `tz`, is read in the machine's
#' time zone, so the same fixture is a different instant on a machine in
#' another zone, and a test can pass on a laptop and fail in CI. querytest
#' cannot fix that, since the instant is decided before it sees the value, so
#' it signals a `querytest_timezone_warning` naming every such column as
#' `table.column`, once per call. Give the column a zone where you build it (`tz = "UTC"`).
#' If the values are already the instants you mean, as from `Sys.time()`,
#' label them with `attr(x, "tzone") <- "UTC"`. To silence the warning
#' instead, wrap the call in
#' `suppressWarnings(..., classes = "querytest_timezone_warning")`. A
#' `POSIXlt` made without `tz` while the `TZ` environment variable is set
#' records that zone's name, so querytest cannot tell it was given none.
#'
#' For a `TIMESTAMPTZ` column, give its type with [mock_table()]. DuckDB's
#' time-zone-aware functions on `TIMESTAMPTZ` (such as `DATE_TRUNC`) need its
#' ICU extension, which DuckDB downloads on first use; on a machine without
#' network access they fail with an "Extension Autoloading Error". Once ICU is loaded,
#' those functions bucket in the session time zone.
#'
#' **The default connection of [run_mocked()] runs in UTC**, whatever the
#' machine's time zone, as in Python querytest, so such a query gives the
#' same rows on every machine. R's duckdb does not bundle ICU, so querytest
#' never loads it just to set the zone: when ICU is installed it is loaded
#' and the zone set to UTC before the query runs; when the query itself makes
#' DuckDB download and load ICU, the query is run again in UTC (once: from
#' then on ICU is installed). A query that needs no ICU never loads it.
#'
#' Your own `connection` keeps whatever zone you give it, and so does a
#' connection from a `querytest.connection` factory (see
#' [querytest_options]). To run in another zone, pass a DuckDB connection on
#' which you have run `SET TimeZone`; the query is translated for it just the
#' same. That statement loads ICU, downloading it if it is not installed, so
#' in a factory it runs for every call, and on a machine that cannot download
#' ICU every query fails, even one that never touches a time zone.
#'
#' @section Dialects:
#' `source_dialect` is a dialect name such as `"postgres"`, `"bigquery"` or
#' `"snowflake"`, optionally followed by settings: see [dialects] for the
#' names and settings. An unknown name is a `querytest_invalid_argument_error`
#' that suggests the nearest names.
#'
#' @param sql The query under test, as a character vector. A vector longer
#'   than one is joined with newlines, so `readLines("query.sql")` works.
#' @param mocks A named list of data frames, one per table to mock, each
#'   holding that table's mock rows (tibbles and data.tables work too), or a
#'   [mock_table()] where columns need types their values cannot give. Each
#'   name is matched to the query's tables after the dialect's identifier
#'   normalization, so in Postgres the name `"orders"` matches an unquoted
#'   `Orders` or `orders` in `sql`. A schema-qualified table needs its
#'   qualified name (`"analytics.orders"`), and a quoted identifier needs its
#'   quotes in the name (`'"Orders"'` for `FROM "Orders"`). A name that
#'   matches nothing suggests the one that would have.
#' @param ... Must be empty. The arguments after `source_dialect` must be
#'   named, as they are keyword-only in Python querytest, so a call that
#'   passes them by position fails with a `querytest_invalid_argument_error`
#'   instead of shifting a value into the wrong argument. So does the removed
#'   `schemas` argument, whose message says how to write it with
#'   [mock_table()].
#' @param source_dialect The dialect `sql` is written in: a dialect name such
#'   as `"postgres"`, `"bigquery"` or `"snowflake"`, optionally followed by
#'   settings. [dialects] lists the names and settings. Defaults to the
#'   `querytest.source_dialect` option; with neither, it is an error (see
#'   [querytest_options]).
#' @param strict If `TRUE`, signal a `querytest_unmocked_table_error` when a
#'   mock key matched no table in the query (usually a typo). **`TRUE` by
#'   default**, as in Python querytest;
#'   the `querytest.strict` option changes the default. Pass
#'   `FALSE` when one shared fixture list is meant to cover several queries.
#' @param select_cte The name of a top-level CTE whose rows to return instead
#'   of the query's final `SELECT`.
#' @param pretty If `TRUE`, format the rewritten SQL one clause per line,
#'   with each mock row on lines of its own, so a snapshot of it diffs
#'   readably. The query is the same either way.
#' @return A single string: the rewritten query, in `source_dialect`.
#'
#' @section Errors:
#' Every error is an R condition inheriting from `querytest_error`, whichever
#' side of the bridge it came from. See [querytest_error] for the classes.
#'
#' @family querytest API
#' @export
#' @examplesIf querytest_available()
#' sql <- "SELECT user_id, COUNT(*) AS n FROM events GROUP BY user_id"
#' cat(render_mocked(
#'   sql,
#'   mocks = list(events = data.frame(user_id = c(1L, 1L, 2L))),
#'   source_dialect = "duckdb"
#' ))
render_mocked <- function(sql,
                          mocks,
                          source_dialect = getOption("querytest.source_dialect"),
                          ...,
                          strict = getOption("querytest.strict", TRUE),
                          select_cte = NULL,
                          pretty = FALSE) {
  call <- sys.call()
  check_named_only(..., fn = "render_mocked", after = "source_dialect", call = call)
  check_source_dialect(source_dialect, call)
  # Rendered in the source dialect, which has no translation gaps, so there
  # is no `strict_translation` to apply.
  render_impl(
    sql, mocks, source_dialect, NULL, strict,
    strict_translation = FALSE, select_cte = select_cte, call = call,
    pretty = pretty
  )$sql
}

#' Rewrite a query against mocks, run it, and return the rows
#'
#' Rewrites `sql` as [render_mocked()] does, renders it in the dialect of the
#' database it will run on (see The dialect it renders in), then runs it with
#' [DBI::dbGetQuery()]. The rewrite happens in Python; execution happens in
#' R, and the result rows never cross into Python.
#'
#' Unlike Python querytest's `run_mocked()`, which runs the query through a
#' Python DB-API connection, this function only shares its name and arguments:
#' it executes over DBI.
#'
#' @section The dialect it renders in:
#' The connection decides, not an argument:
#'
#' * `connection = NULL` (a fresh DuckDB database) or a DuckDB connection: the query
#'   is rendered for DuckDB, so `run_mocked(postgres_sql, mocks, "postgres")`
#'   translates and runs.
#' * A SQLite connection (RSQLite's `SQLiteConnection`): rendered for SQLite.
#' * Any other connection: querytest takes it to speak `source_dialect`, and
#'   nothing is translated. Write `sql` in the dialect of the database
#'   `connection` reaches.
#'
#' Only DuckDB and SQLite are recognised, because a driver names a wire
#' protocol rather than a dialect: RPostgres reaches Postgres and Redshift,
#' and odbc reaches anything, so guessing from those could translate a query
#' into the wrong dialect without a word.
#'
#' When the query is translated, any construct that may not keep its meaning
#' (a translation gap) is reported as one `querytest_translation_gap_warning`
#' naming every gap, or as an error with `strict_translation = TRUE`. To see the SQL that runs, use
#' `to_sql(analyze(sql, mocks, source_dialect), "duckdb")` (or `"sqlite"`).
#'
#' @section Bind parameters:
#' A query with placeholders runs with `params`, as in Python querytest.
#' querytest does not read, count or check the values: they go to
#' [DBI::dbGetQuery()] as they are, and a wrong number or name is the
#' driver's error, as a `querytest_execution_error`. The placeholders are
#' translated with the rest of the query: from Postgres, `%s` becomes `?`
#' and `%(name)s` becomes `$name` on DuckDB and `:name` on SQLite. Any other
#' connection gets them as written.
#'
#' duckdb's R driver binds by position only, so on DuckDB, the default
#' connection included, use positional placeholders (`?`, `$1`, or `%s` from
#' Postgres) and an unnamed list. This differs from Python querytest, whose
#' DuckDB driver binds named parameters too, so a test with named
#' placeholders that passes there fails here. RSQLite takes both, but a numbered
#' placeholder (`@1`, from Postgres `$1`) needs an unnamed list too.
#'
#' ```r
#' run_mocked(
#'   "SELECT id FROM orders WHERE amount > %s", list(orders = orders),
#'   "postgres", params = list(10L)
#' )
#' ```
#'
#' @section The default connection:
#' With `connection = NULL`, a fresh in-memory DuckDB database is opened for the call
#' and closed afterwards, so every call is hermetic.
#'
#' An empty DuckDB database has no real tables, so every table the query reads
#' must be mocked. If one is not, you get a `querytest_passthrough_error`
#' naming it. Pass your own `connection` to let unmocked tables resolve against a
#' real database.
#'
#' Its session time zone is UTC wherever DuckDB's ICU extension is involved:
#' see "Timestamps and time zones" in [render_mocked()].
#'
#' The default connection returns `BIGINT` results as doubles. For exact
#' 64-bit results, pass
#' `connection = DBI::dbConnect(duckdb::duckdb(bigint = "integer64"))`, or
#' configure the default connection project-wide with the
#' `querytest.connection` option (see
#' [querytest_options]).
#'
#' @inheritParams render_mocked
#' @param strict_translation If `TRUE`, signal a
#'   `querytest_unfaithful_translation_error` when translating the query for
#'   the database it runs on leaves a translation gap, a construct that may
#'   not keep its meaning. If `FALSE` (the default, or the
#'   `querytest.strict_translation` option), the gaps are reported as one
#'   `querytest_translation_gap_warning`. See [translation_gaps()].
#' @param connection A [DBI][DBI::DBI] connection to run the rewritten query
#'   on, or `NULL` for a fresh in-memory DuckDB database, configured by the
#'   `querytest.connection` option if it is set (see [querytest_options]). It
#'   also decides the dialect the query is rendered in (see The dialect it
#'   renders in). Called `connection`, not DBI's usual `con`, because the
#'   argument has the same name as in Python querytest; `con =` is an error
#'   that says so.
#' @param params Values for the query's bind parameters, passed unchanged to
#'   [DBI::dbGetQuery()] as its `params`: `NULL` (the default) for none, an
#'   unnamed list or atomic vector for positional placeholders, or a named
#'   list for named ones. See Bind parameters.
#' @param pretty If `TRUE`, format the SQL that is run one clause per line.
#'   Only the text sent to the database changes.
#' @return A data frame of result rows, as returned by the DBI driver. If the
#'   database rejects the query, a `querytest_execution_error` carries the
#'   rewritten SQL in its `sql` field and the driver's error in `parent` (see
#'   [querytest_error]).
#' @family querytest API
#' @export
#' @examplesIf querytest_available()
#' run_mocked(
#'   "SELECT status, SUM(amount) AS total FROM orders GROUP BY status ORDER BY status",
#'   mocks = list(orders = data.frame(
#'     status = c("paid", "paid", "refunded"),
#'     amount = c(10L, 15L, 7L)
#'   )),
#'   source_dialect = "postgres"
#' )
run_mocked <- function(sql,
                       mocks,
                       source_dialect = getOption("querytest.source_dialect"),
                       ...,
                       strict = getOption("querytest.strict", TRUE),
                       strict_translation = getOption("querytest.strict_translation", FALSE),
                       select_cte = NULL,
                       connection = NULL,
                       params = NULL,
                       pretty = FALSE) {
  call <- sys.call()
  check_named_only(..., fn = "run_mocked", after = "source_dialect", call = call)
  check_removed_options(call)
  check_connection(connection, call)
  check_params(params, call)
  check_source_dialect(source_dialect, call)
  target_dialect <- run_target(source_dialect, connection)

  rendered <- render_impl(
    sql, mocks, source_dialect, target_dialect, strict,
    strict_translation, select_cte, call,
    pretty = pretty
  )
  if (!is.null(target_dialect)) {
    signal_translation_gaps(
      rendered$gaps, source_dialect, target_dialect,
      engine_description(connection), call
    )
  }

  if (is.null(connection)) {
    if (length(rendered$passthrough) > 0L) {
      qt_abort(
        "querytest_passthrough_error",
        paste0(
          "The query reads table(s) with no mock: ",
          quoted(rendered$passthrough), ". With `connection = NULL` the ",
          "query runs on an empty in-memory DuckDB database, so every table ",
          "must be mocked. Add a mock, or pass a `connection` where the table ",
          "exists.",
          lines_after(describe_mock_suggestions(mock_suggestions(rendered$matching)))
        ),
        call = call,
        passthrough = rendered$passthrough
      )
    }
    connection <- default_con(call)
    on.exit(DBI::dbDisconnect(connection, shutdown = TRUE), add = TRUE)
    return(run_on_default(
      connection, rendered, mocks, source_dialect, target_dialect, call, params
    ))
  }

  run_query(connection, rendered, mocks, source_dialect, target_dialect, call, params)
}

#' Analyse a query against a set of mocks without rendering it
#'
#' Parses `sql`, finds its real-table references, and matches them against
#' `mocks`. The result reports which tables were **mocked**, which were left
#' as **passthrough**, which mock keys went **unused** (matched no table,
#' usually a typo), which [mock_table()] `types` names were **ignored**
#' (matched no column of their mock), and the query's top-level CTE names.
#' Printing it is the quickest way to find out why a mock did not apply.
#'
#' `analyze()` does not build the mock CTEs, so it reports what matched even
#' when the mock rows themselves could not be rendered. Unlike
#' [render_mocked()] it has no `strict` argument: it reports facts, and
#' `strict` is a policy applied on top of them.
#'
#' @inheritParams render_mocked
#' @param ... Must be empty. `analyze()` no longer takes `schemas`, as its
#'   fourth argument or by name: either is a
#'   `querytest_invalid_argument_error` that says how to write it with
#'   [mock_table()].
#' @return A `querytest_plan`: a list with character vectors `mocked`,
#'   `passthrough` and `unused_mocks` (all sorted normalized names) and
#'   `cte_names` (in declaration order); `ignored_types`, a named list
#'   giving, for each mock whose [mock_table()] `types` has names that
#'   matched no column of its data frame, those names as written, keyed by
#'   the mock's normalized name; `suggestions`, a named list giving, for each unused
#'   mock that was probably meant for a passthrough table (same table name,
#'   different case, or a near-miss typo), the key(s) that would match it;
#'   plus the `inputs` it was built from.
#'   It holds no Python objects, so it can be saved and reloaded. Use
#'   [to_sql()] and [translation_gaps()] on it.
#' @family querytest API
#' @export
#' @examplesIf querytest_available()
#' plan <- analyze(
#'   "SELECT * FROM events e JOIN dim_date d ON e.d = d.d",
#'   mocks = list(events = data.frame(d = 1L), evnets = data.frame(d = 1L)),
#'   source_dialect = "duckdb"
#' )
#' plan
analyze <- function(sql,
                    mocks,
                    source_dialect = getOption("querytest.source_dialect"),
                    ...) {
  call <- sys.call()
  check_no_more(..., fn = "analyze", call = call)
  check_source_dialect(source_dialect, call)
  inputs <- prepare_inputs(sql, mocks, source_dialect, call)
  v <- bridge_call(
    "analyze", inputs$sql, inputs$mocks, source_dialect, inputs$types,
    call = call
  )
  structure(
    list(
      mocked = chr(v$mocked),
      passthrough = chr(v$passthrough),
      unused_mocks = chr(v$unused_mocks),
      cte_names = chr(v$cte_names),
      ignored_types = inputs$ignored_types,
      suggestions = mock_suggestions(inputs$matching),
      inputs = list(
        sql = inputs$sql,
        mocks = mocks,
        source_dialect = source_dialect
      )
    ),
    class = "querytest_plan"
  )
}

#' Render a plan's rewritten SQL
#'
#' The R counterpart of Python's `RewritePlan.to_sql()`: renders the query
#' that [analyze()] analysed, with its mocks injected as CTEs. This is the one
#' place to ask for the rewritten query in a dialect other than its source,
#' such as the DuckDB SQL that [run_mocked()] runs:
#' `to_sql(analyze(sql, mocks, "postgres"), "duckdb")`.
#'
#' Translating is what you asked for here, so translation gaps are not
#' signalled, as in Python's `RewritePlan.to_sql()`: ask [translation_gaps()]
#' for them. (Only [run_mocked()], which translates without being asked,
#' warns.)
#'
#' @param plan A `querytest_plan` from [analyze()].
#' @param target_dialect The dialect to render in, named as for
#'   `source_dialect`. `NULL`, the default, means the plan's `source_dialect`.
#' @param ... Must be empty. `pretty` must be named, as it is keyword-only in
#'   Python's `RewritePlan.to_sql()`.
#' @inheritParams render_mocked
#' @return A single string.
#' @family plan
#' @export
#' @examplesIf querytest_available()
#' plan <- analyze("SELECT * FROM t", list(t = data.frame(x = 1L)), "duckdb")
#' cat(to_sql(plan, target_dialect = "postgres"))
to_sql <- function(plan, target_dialect = NULL, select_cte = NULL, ...,
                   pretty = FALSE) {
  call <- sys.call()
  check_named_only(..., fn = "to_sql", after = "select_cte", call = call)
  check_plan(plan, call)
  i <- plan$inputs
  render_impl(
    i$sql, i$mocks, i$source_dialect, target_dialect,
    strict = FALSE, strict_translation = FALSE, select_cte = select_cte,
    call = call, pretty = pretty
  )$sql
}

#' Constructs that would not translate faithfully
#'
#' The R counterpart of Python's `RewritePlan.translation_gaps()`: the
#' constructs that translating the plan's query to `target_dialect` could not
#' render faithfully. These are what `strict_translation = TRUE` errors on,
#' and what a `querytest_translation_gap_warning` from [run_mocked()] names
#' otherwise.
#'
#' A gap is a construct that may not keep its meaning in `target_dialect`,
#' such as an integer division whose operands cannot be proven integer, or
#' Snowflake's `RANDOM(42)` ("RANDOM with seed is not supported in DuckDB"),
#' on mocked columns as on passthrough ones. Their texts are querytest's and
#' those of sqlglot, the library it translates with. A gap can depend on
#' a mocked column's type: Snowflake's `EXTRACT(NANOSECOND FROM tm)` is one
#' for DuckDB when [mock_table()] types `tm` as `TIME`. Rendering in the source
#' dialect itself has none.
#'
#' @param plan A `querytest_plan` from [analyze()].
#' @param target_dialect The dialect to translate to, named as for
#'   `source_dialect`. `NULL`, the default, means the plan's `source_dialect`,
#'   for which there are no gaps.
#' @return A sorted character vector, empty when there are no gaps.
#' @family plan
#' @export
#' @examplesIf querytest_available()
#' plan <- analyze("SELECT a / b AS r FROM t", list(), "postgres")
#' translation_gaps(plan, "duckdb")
translation_gaps <- function(plan, target_dialect = NULL) {
  call <- sys.call()
  check_plan(plan, call)
  i <- plan$inputs
  check_string(target_dialect, "target_dialect", call, null_ok = TRUE)
  inputs <- prepare_inputs(i$sql, i$mocks, i$source_dialect, call)
  check_dialects(i$source_dialect, target_dialect, call)
  chr(bridge_call(
    "translation_gaps", inputs$sql, inputs$mocks, i$source_dialect,
    inputs$types, target_dialect,
    call = call
  ))
}

#' @export
format.querytest_plan <- function(x, ...) {
  show <- function(v) if (length(v)) paste(v, collapse = ", ") else "(none)"
  header <- paste0("<querytest_plan> source dialect: ", x$inputs$source_dialect)
  unused <- if (length(x$unused_mocks)) {
    c(
      paste0("! unused mocks: ", show(x$unused_mocks)),
      "  These mock keys matched no table in the query. Usually a typo.",
      paste0("  ", describe_mock_suggestions(x$suggestions))[length(x$suggestions) > 0L]
    )
  } else {
    "  unused mocks: (none)"
  }
  ignored <- x$ignored_types
  if (length(ignored)) {
    shown <- sort(names(ignored))
    unused <- c(
      unused,
      "  ignored types: `types` names that match no column of the mock's rows",
      paste0("    ", shown, ": ", vapply(ignored[shown], show, character(1)))
    )
  }
  c(
    header,
    unused,
    paste0("  mocked:       ", show(x$mocked)),
    paste0("  passthrough:  ", show(x$passthrough)),
    paste0("  CTEs:         ", show(x$cte_names))
  )
}

#' @export
print.querytest_plan <- function(x, ...) {
  writeLines(format(x, ...))
  invisible(x)
}

# --- internals ---------------------------------------------------------------

# The dialect run_mocked() renders in, from the connection it will run on:
# DuckDB for `connection = NULL` or a DuckDB connection, SQLite for an RSQLite
# connection, and otherwise NULL (the source dialect, untranslated). A driver
# names a wire protocol, not a dialect, so no other engine is inferred. NULL
# too when the source already is that engine's dialect, so a source with
# settings ("duckdb, normalization_strategy = case_sensitive") renders as
# written.
run_target <- function(source_dialect, connection) {
  engine <- if (is.null(connection) || inherits(connection, "duckdb_connection")) {
    "duckdb"
  } else if (inherits(connection, "SQLiteConnection")) {
    "sqlite"
  }
  if (is.null(engine) || identical(dialect_name(source_dialect), engine)) {
    return(NULL)
  }
  engine
}

# Where run_mocked() runs the query, for the translation-gap warning: the
# words querytest-py's engine table uses, for the connections run_target()
# recognises.
engine_description <- function(connection) {
  if (is.null(connection)) {
    "an in-memory DuckDB database (no `connection`)"
  } else if (inherits(connection, "duckdb_connection")) {
    "your DuckDB connection"
  } else {
    "your SQLite connection"
  }
}

render_impl <- function(sql, mocks, source_dialect, target_dialect,
                        strict, strict_translation, select_cte, call,
                        pretty = FALSE, collapse_mocks = FALSE) {
  check_flag(strict, "strict", call)
  check_flag(strict_translation, "strict_translation", call)
  check_flag(pretty, "pretty", call)
  check_string(target_dialect, "target_dialect", call, null_ok = TRUE)
  check_string(select_cte, "select_cte", call, null_ok = TRUE)
  inputs <- prepare_inputs(
    sql, mocks, source_dialect, call,
    strict = strict, render = TRUE
  )
  check_dialects(source_dialect, target_dialect, call)
  out <- bridge_call(
    "render", inputs$sql, inputs$mocks, source_dialect, target_dialect,
    inputs$types, strict_translation, select_cte, pretty, collapse_mocks,
    call = call
  )
  list(
    sql = out$sql, passthrough = chr(out$passthrough), gaps = chr(out$gaps),
    matching = inputs$matching, collapsed = isTRUE(out$collapsed)
  )
}

check_sql <- function(sql, call) {
  if (!is.character(sql) || length(sql) == 0L || anyNA(sql)) {
    qt_abort(
      "querytest_invalid_argument_error",
      "`sql` must be a non-empty character vector with no NA.",
      call = call
    )
  }
  paste(sql, collapse = "\n")
}

check_string <- function(x, arg, call, null_ok = FALSE) {
  if (null_ok && is.null(x)) {
    return(invisible(x))
  }
  if (!is.character(x) || length(x) != 1L || is.na(x) || x == "") {
    qt_abort(
      "querytest_invalid_argument_error",
      paste0("`", arg, "` must be a single non-empty string",
             if (null_ok) " or NULL", "."),
      call = call
    )
  }
  invisible(x)
}

check_flag <- function(x, arg, call) {
  if (!is.logical(x) || length(x) != 1L || is.na(x)) {
    qt_abort(
      "querytest_invalid_argument_error",
      paste0("`", arg, "` must be TRUE or FALSE."),
      call = call
    )
  }
  invisible(x)
}

check_plan <- function(plan, call) {
  if (!inherits(plan, "querytest_plan")) {
    qt_abort(
      "querytest_invalid_argument_error",
      "`plan` must be a querytest_plan from `analyze()`.",
      call = call
    )
  }
  invisible(plan)
}

chr <- function(x) as.character(unlist(x))
