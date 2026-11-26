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
#' * `querytest_python_version_warning`: the installed querytest Python
#'   package is newer than this version of the R package was tested with.
#'   It probably works; [install_querytest()] with `force = TRUE` installs
#'   the tested version.
#'
#' @seealso [querytest_error] for the errors.
#' @name querytest_warning
#' @family querytest API
NULL
