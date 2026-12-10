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

# One warning per call listing every Translation gap, exactly as
# querytest-py's translation_gaps() reports them: its own (integer division)
# and sqlglot's "unsupported" messages (querytest-r#25, #37).
signal_translation_gaps <- function(gaps, dialect, call = NULL) {
  if (length(gaps) == 0L) {
    return(invisible(gaps))
  }
  n <- length(gaps)
  qt_warn(
    "querytest_translation_warning",
    paste0(
      n, " translation gap", if (n > 1L) "s", " for ", dialect, ": ",
      if (n > 1L) "constructs that" else "a construct that",
      " may not keep ", if (n > 1L) "their" else "its", " meaning.\n",
      paste0("* ", gaps, collapse = "\n"),
      "\nSet `strict_translation = TRUE` to make this an error."
    ),
    call = call,
    gaps = gaps,
    dialect = dialect
  )
  invisible(gaps)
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
#' `testthat::expect_warning(expr, class = "querytest_translation_warning")`
#' tests for one. The more specific classes are:
#'
#' * `querytest_translation_warning`: rendering for the target dialect left
#'   one or more *translation gaps*, constructs that may not keep their
#'   meaning. These are querytest's own (an integer division whose operands
#'   cannot be proven integer) and the warnings of sqlglot, the SQL engine
#'   behind querytest (for example `EXTRACT(epoch FROM <timestamptz>)` from
#'   Postgres to DuckDB). One warning is signalled per call, listing every
#'   gap; its `gaps` field holds them as a character vector and `dialect`
#'   the dialect rendered. They are the same gaps [translation_gaps()]
#'   returns, and with `strict_translation = TRUE` they are an error instead.
#' * `querytest_large_mock_warning`: a mock being rendered has 100,000 rows
#'   or more. Mocks are meant to be small: one this large is slow to render
#'   and slower to run, and its SQL may be more than some engines accept in
#'   one statement. The SQL is still rendered. To test against that much
#'   data, load it into a table and leave the table unmocked.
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
