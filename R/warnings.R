# Classed warnings. Every warning this package signals inherits
# `querytest_warning`, so `suppressWarnings(expr, classes = "querytest_warning")`
# silences exactly querytest's warnings and `expect_warning(class = )` tests
# each one.

qt_warn <- function(class, message, call = NULL, ...) {
  cnd <- warningCondition(
    message,
    ...,
    class = unique(c(class, "querytest_warning")),
    call = call
  )
  warning(cnd)
}

# One warning per run_mocked() call listing every translation gap, exactly as
# querytest-py's translation_gaps() reports them (querytest-r#25, #37), in
# Python's TranslationGapWarning wording with the arguments written the R way
# (querytest-r#55). Only run_mocked() signals it: there the translation was
# implied by the connection, while to_sql() is an explicit request for
# another dialect and translation_gaps() is how to ask about one.
signal_translation_gaps <- function(gaps, source_dialect, target_dialect,
                                    where, call = NULL) {
  if (length(gaps) == 0L) {
    return(invisible(gaps))
  }
  gaps <- sort(gaps, method = "radix")
  qt_warn(
    "querytest_translation_gap_warning",
    paste0(
      "run_mocked() runs this query on ", where, ", so it translated it from ",
      source_dialect, " to ", target_dialect, ", and these constructs may ",
      "not keep their ", source_dialect, " meaning: ",
      paste(gaps, collapse = "; "),
      ". Pass `strict_translation = TRUE` to raise instead, or ",
      "`connection =` to a ", source_dialect, " database to run it ",
      "untranslated."
    ),
    call = call,
    gaps = gaps,
    dialect = target_dialect
  )
  invisible(gaps)
}

# One warning per call listing every mock date-time column with no time zone
# (querytest-r#45), as `table.column`. Like the translation warning, it names
# everything at once and is silenced by fixing the input or by class.
signal_tzless_datetimes <- function(columns, call = NULL) {
  if (length(columns) == 0L) {
    return(invisible(columns))
  }
  n <- length(columns)
  zone <- machine_time_zone()
  qt_warn(
    "querytest_timezone_warning",
    paste0(
      n, if (n == 1L) " mock date-time column has" else " mock date-time columns have",
      " no time zone:\n",
      paste0("  * ", columns, collapse = "\n"), "\n",
      "A date-time made from text without `tz`, such as ",
      "`as.POSIXct(\"2024-01-31 21:00:00\")`, is read in the machine's time zone",
      if (!is.na(zone)) paste0(" (here ", zone, ")"),
      ", so the same fixture is a different instant on a machine in another ",
      "zone, and a test can pass on one and fail on the other.\n",
      "Give the column a time zone where you build it, e.g. ",
      "`as.POSIXct(\"2024-01-31 21:00:00\", tz = \"UTC\")`. If its values are ",
      "already the instants you mean (as from `Sys.time()`), label them with ",
      "`attr(x, \"tzone\") <- \"UTC\"`."
    ),
    call = call,
    columns = columns
  )
  invisible(columns)
}

machine_time_zone <- function() {
  zone <- Sys.getenv("TZ")
  if (nzchar(zone)) {
    return(zone)
  }
  tryCatch(suppressWarnings(Sys.timezone()), error = function(e) NA_character_)
}

# Python warning class -> R warning class. The bridge reports querytest's own
# Python warnings as data (inst/python/querytest_bridge.py); each becomes a
# classed R warning with Python's message.
python_warning_classes <- c(
  LargeMockWarning = "querytest_large_mock_warning"
)

signal_python_warnings <- function(reported, call = NULL) {
  for (w in reported) {
    qt_warn(
      unname(python_warning_classes[w$class]),
      w$message,
      call = call,
      python_class = w$class
    )
  }
  invisible(NULL)
}

#' Warnings signalled by querytest
#'
#' Every warning querytest signals inherits from `querytest_warning`, so
#' `suppressWarnings(expr, classes = "querytest_warning")` silences them and
#' `testthat::expect_warning(expr, class = "querytest_translation_gap_warning")`
#' tests for one. The more specific classes are:
#'
#' * `querytest_translation_gap_warning`: [run_mocked()] translated the
#'   query to the dialect of the database it runs on, and the translation
#'   left one or more *translation gaps*, constructs that may not keep their
#'   meaning. These are querytest's own (an integer division whose operands
#'   cannot be proven integer) and the warnings of sqlglot, which does the
#'   translating (for example a seeded `RANDOM(42)` from Snowflake to DuckDB,
#'   which DuckDB cannot seed). One warning is signalled per call, naming
#'   every gap; its `gaps` field holds them as a character vector and
#'   `dialect` the dialect the query was translated to. They are the same
#'   gaps [translation_gaps()] returns, and with `strict_translation = TRUE`
#'   they are an error instead. [to_sql()] never signals it: asking for
#'   another dialect by name is not a surprise.
#' * `querytest_large_mock_warning`: a mock being rendered has 100,000 rows
#'   or more. Mocks are meant to be small: one this large is slow to render
#'   and slower to run, and its SQL may be more than some engines accept in
#'   one statement. The SQL is still rendered. To test against that much
#'   data, load it into a table and leave the table unmocked.
#' * `querytest_timezone_warning`: a mock date-time column (`POSIXct` or
#'   `POSIXlt`) has no time zone, as with `as.POSIXct("2024-01-31 21:00:00")`.
#'   Such a value was read in the machine's time zone, so the same fixture is
#'   a different instant on another machine, and a test can pass on a laptop
#'   and fail in CI. One warning is signalled per call that renders mocks,
#'   listing every such column of a mock the query uses; its `columns` field
#'   holds them as `table.column`. Empty and all-`NA` columns are left out.
#'   Give the column a zone where you build it (`tz = "UTC"`), or label
#'   values that are already the instants you mean with
#'   `attr(x, "tzone") <- "UTC"`; or silence it with
#'   `suppressWarnings(expr, classes = "querytest_timezone_warning")`. See the
#'   Timestamps and time zones section of [render_mocked()].
#' * `querytest_bigint_precision_warning`: [run_mocked()] read back a
#'   result with double columns beyond `2^53` while a mock the query uses
#'   holds `integer64` values that large. A connection that returns `BIGINT`
#'   as doubles, as the default one does, rounds such integers, so the rows
#'   may look right and not be. Its `columns` field holds the result columns
#'   and `mock_columns` the mock columns, as `table.column`. Use a connection
#'   that returns `integer64`, such as
#'   `DBI::dbConnect(duckdb::duckdb(bigint = "integer64"))`.
#' * `querytest_python_version_warning`: the installed querytest Python
#'   package is newer than this version of the R package was tested with.
#'   It probably works; the message says how to use a tested version.
#' * `querytest_not_installed_warning`: when querytest was loaded, Python
#'   was already running without the querytest Python package. Loading still
#'   works; the message says what to do, and the first call that needs Python
#'   is a `querytest_not_installed_error` unless it has been fixed by then.
#'
#' @seealso [querytest_error] for the errors.
#' @name querytest_warning
#' @family querytest API
NULL
