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

# Re-signal what sqlglot logged while rendering (querytest-r#37). The bridge
# has already de-duplicated the messages within the call.
signal_translation_warnings <- function(messages, dialect, call = NULL) {
  for (msg in messages) {
    qt_warn(
      "querytest_translation_warning",
      paste0("sqlglot, rendering for ", dialect, ": ", msg),
      call = call,
      sqlglot_message = msg,
      dialect = dialect
    )
  }
  invisible(messages)
}

#' Warnings signalled by querytest
#'
#' Every warning querytest signals inherits from `querytest_warning`, so
#' `suppressWarnings(expr, classes = "querytest_warning")` silences them and
#' `testthat::expect_warning(expr, class = "querytest_translation_warning")`
#' tests for one. The more specific classes are:
#'
#' * `querytest_translation_warning`: sqlglot, the SQL engine behind
#'   querytest, reported that it could not render a construct faithfully in
#'   the target dialect, for example `EXTRACT(epoch FROM <timestamptz>)` from
#'   Postgres to DuckDB. The condition's `sqlglot_message` field holds
#'   sqlglot's own message and `dialect` the dialect being rendered. Each
#'   distinct message is signalled once per call.
#'
#' @seealso [querytest_error] for the errors.
#' @name querytest_warning
#' @family querytest API
NULL
