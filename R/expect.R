# A testthat expectation for query results (querytest-r#28). testthat and
# waldo are in Suggests: whoever calls an expectation is already in testthat.

#' Expect a query to return the given rows
#'
#' Runs `sql` against `mocks` with [run_mocked()] and compares the rows with
#' `expected`. A testthat expectation: use it inside `test_that()`.
#'
#' @section Comparison:
#' The comparison is about rows, not containers:
#'
#' * Tibbles, data.tables and data frames compare alike; row names are
#'   ignored.
#' * Integer and double compare by value, so `COUNT(*)`, which DuckDB returns
#'   as a double, equals `2L`. Doubles compare with testthat's usual
#'   tolerance.
#' * Date-times compare as instants: a different time zone attribute alone
#'   is not a difference. A `TIMESTAMP` comes back from DuckDB labelled UTC.
#'   Give the date-times in `expected` a time zone, as in
#'   `as.POSIXct("2024-01-31 23:30", tz = "UTC")`. Without `tz` they are read
#'   in the machine's zone, so the same test can pass on one machine and fail
#'   on another.
#' * Column names must match, and every other type difference (Date against
#'   character, factor against character) counts.
#' * Column order counts too, because a query fixes it with its `SELECT`
#'   list. Pass `ignore_col_order = TRUE` to match columns by name instead,
#'   for an `expected` built in another order, as `dplyr::summarise()` or
#'   `tibble::tribble()` may build it. If the columns match apart from their
#'   order, the failure says so.
#' * Row order counts, because SQL only promises an order the query asks for
#'   with `ORDER BY`. Pass `ignore_row_order = TRUE` to compare the rows as a
#'   set. If the rows match apart from their order, the failure says so.
#'
#' On failure it prints the differences, then the rewritten SQL that ran,
#' pretty-printed, with each mock as one line, and cut to its first 30 lines.
#'
#' @section The SQL in a failure:
#' The SQL is your query as querytest rewrote and ran it, in the dialect it
#' ran in (DuckDB's for `connection = NULL`), which may read differently from
#' the dialect you wrote it in. With `select_cte`, it ends with
#' `SELECT * FROM` that CTE.
#'
#' Each mock is one line, `<name> AS (<N mock rows>)`: the CTE that stands
#' in for the table (`__qt_mock__shop__orders` for `shop.orders`) and the
#' number of rows you gave it. The rows themselves are left out, so the 30
#' lines go to your query, and the SQL does not run as shown. The last line
#' names the call that gives the whole statement, mock rows included: fill
#' in `...` from the test. It is
#' `to_sql(analyze(...), "duckdb", pretty = TRUE)` for a query that was
#' translated (with `select_cte` too, if you passed it), and
#' `render_mocked(..., pretty = TRUE)` for one that ran as written.
#'
#' If the query reads no mock, or querytest cannot shorten the mocks this
#' way, the SQL is shown as it ran, and there is a last line only when lines
#' were cut.
#'
#' @section Snapshots:
#' There is no snapshot expectation. To snapshot the SQL that ran, use
#' `testthat::expect_snapshot(cat(to_sql(analyze(...), "duckdb", pretty = TRUE)))`.
#' `pretty = TRUE` puts each clause and each mock row on lines of its own, so
#' the snapshot diffs readably. [render_mocked()] gives the SQL in the source
#' dialect instead, which is what runs only on your own `connection`.
#'
#' @inheritParams run_mocked
#' @param expected A data frame (or tibble) of the rows you expect.
#' @param ... Other arguments to [run_mocked()], by name:
#'   `strict_translation`, `select_cte`, `connection`, `params`, `pretty`.
#'   The dialect the query runs in follows from `connection`, as in
#'   [run_mocked()].
#' @param strict As in [run_mocked()]: `TRUE` by default (or the
#'   `querytest.strict` option), so a mock key that matches nothing is an
#'   error rather than a test of the wrong table.
#' @param ignore_row_order If `TRUE`, compare the rows in any order.
#' @param ignore_col_order If `TRUE`, compare the columns in any order,
#'   matching them by name. Both sides must still have the same column
#'   names.
#' @return The result rows, invisibly, so expectations can be chained.
#' @family testing
#' @export
#' @examplesIf querytest_available() && requireNamespace("testthat", quietly = TRUE)
#' testthat::test_that("revenue is summed by status", {
#'   expect_query_result(
#'     "SELECT status, SUM(amount) AS total FROM orders GROUP BY status",
#'     list(orders = data.frame(
#'       status = c("paid", "paid", "refunded"),
#'       amount = c(10L, 15L, 7L)
#'     )),
#'     data.frame(status = c("paid", "refunded"), total = c(25, 7)),
#'     source_dialect = "postgres",
#'     ignore_row_order = TRUE
#'   )
#' })
expect_query_result <- function(sql,
                                mocks,
                                expected,
                                source_dialect = getOption("querytest.source_dialect"),
                                ...,
                                strict = getOption("querytest.strict", TRUE),
                                ignore_row_order = FALSE,
                                ignore_col_order = FALSE) {
  call <- sys.call()
  check_expect_installed(call)
  check_expected(expected, call)
  check_flag(ignore_row_order, "ignore_row_order", call)
  check_flag(ignore_col_order, "ignore_col_order", call)
  dots <- list(...)
  if (length(dots) && (is.null(names(dots)) || any(names(dots) == ""))) {
    qt_abort(
      "querytest_invalid_argument_error",
      paste0(
        "Arguments in `...` are passed to `run_mocked()` and must be named, ",
        "e.g. `connection = con` or `select_cte = \"totals\"`."
      ),
      call = call
    )
  }
  check_removed_arguments(names(dots), "run_mocked", call, called = "expect_query_result")
  check_passed_on(names(dots), call)

  act <- as_called_from(run_mocked(sql, mocks, source_dialect, ..., strict = strict), call)

  actual_rows <- comparable_rows(act)
  expected_rows <- comparable_rows(expected)
  if (ignore_col_order) {
    actual_rows <- order_cols_like(actual_rows, expected_rows)
  }
  if (ignore_row_order) {
    actual_rows <- sort_rows(actual_rows)
    expected_rows <- sort_rows(expected_rows)
  }
  diff <- compare_rows(actual_rows, expected_rows)
  ok <- length(diff) == 0L

  message <- if (ok) "" else {
    # Say which orders differ: a hint fires when putting that order right is
    # needed, and with the other put right too, enough.
    same_if <- function(rows, cols) {
      a <- if (cols) order_cols_like(actual_rows, expected_rows) else actual_rows
      e <- expected_rows
      if (rows) {
        a <- sort_rows(a)
        e <- sort_rows(e)
      }
      length(compare_rows(a, e)) == 0L
    }
    same_in_any_order <- same_if(rows = TRUE, cols = TRUE)
    reordered_cols <- !ignore_col_order && same_in_any_order &&
      !same_if(rows = TRUE, cols = FALSE)
    reordered <- !ignore_row_order && same_in_any_order &&
      !same_if(rows = FALSE, cols = TRUE)
    rendered <- rendered_for_failure(sql, mocks, source_dialect, dots)
    paste(
      c(
        "The query's rows differ from `expected`.",
        if (reordered_cols) {
          paste0(
            "They are the same columns in a different order. If the order ",
            "does not matter, pass `ignore_col_order = TRUE`; otherwise match ",
            "the query's `SELECT` list."
          )
        },
        if (reordered) {
          paste0(
            "They are the same rows in a different order. If the query should ",
            "fix the order, add an `ORDER BY` to it; if the order does not ",
            "matter, pass `ignore_row_order = TRUE`."
          )
        },
        paste(diff, collapse = "\n\n"),
        rendered
      ),
      collapse = "\n\n"
    )
  }
  testthat::expect(ok, message)
  invisible(act)
}

# querytest's conditions from `expr`, attributed to `call`: the user called
# expect_query_result(), not the run_mocked() inside it (querytest-r#49).
as_called_from <- function(expr, call) {
  withCallingHandlers(
    expr,
    querytest_error = function(e) {
      e$call <- call
      stop(e)
    },
    querytest_warning = function(w) {
      w$call <- call
      warning(w)
      invokeRestart("muffleWarning")
    }
  )
}

has_namespace <- function(pkg) requireNamespace(pkg, quietly = TRUE)

check_expect_installed <- function(call = NULL) {
  missing <- c("testthat", "waldo")[!vapply(c("testthat", "waldo"), has_namespace, logical(1))]
  if (length(missing)) {
    qt_abort(
      "querytest_dependency_error",
      paste0(
        "`expect_query_result()` needs the ", quoted(missing),
        " package", if (length(missing) > 1L) "s", ". Install ",
        if (length(missing) > 1L) "them" else "it",
        " with `install.packages(", deparse(missing), ")`."
      ),
      call = call,
      packages = missing
    )
  }
  invisible(TRUE)
}

check_expected <- function(expected, call = NULL) {
  if (is.data.frame(expected)) {
    return(invisible(expected))
  }
  hint <- if (is.character(expected) && length(expected) == 1L) {
    paste0(
      " `expected` comes third, after `mocks`: if \"", expected, "\" is the ",
      "dialect, pass it as `source_dialect = \"", expected, "\"`, or set it ",
      "once with `options(querytest.source_dialect = )`."
    )
  }
  qt_abort(
    "querytest_invalid_argument_error",
    paste0(
      "`expected` must be a data frame of the rows you expect, not ",
      describe_obj(expected), ".", hint
    ),
    call = call,
    argument = "expected"
  )
}

# The container and its row names do not matter, nor a date-time's time zone
# attribute: rows compare as values and date-times as instants.
comparable_rows <- function(x) {
  x <- as.data.frame(x, stringsAsFactors = FALSE, optional = TRUE)
  class(x) <- "data.frame"
  rownames(x) <- NULL
  for (i in seq_along(x)) {
    col <- x[[i]]
    if (inherits(col, "POSIXlt")) {
      col <- as.POSIXct(col)
    }
    if (inherits(col, "POSIXct")) {
      attr(col, "tzone") <- "UTC"
    }
    x[[i]] <- col
  }
  x
}

# `x` with its columns in the order of `like`'s, matched by name, when the
# two have the same names (duplicates matched in turn). Otherwise `x` as it
# is, so the comparison reports the names that differ.
order_cols_like <- function(x, like) {
  have <- make.unique(names(x))
  want <- make.unique(names(like))
  if (length(have) != length(want) || !setequal(have, want)) {
    return(x)
  }
  idx <- match(want, have)
  out <- x[idx]
  # `[` would make duplicate names unique.
  names(out) <- names(x)[idx]
  out
}

sort_rows <- function(x) {
  if (ncol(x) == 0L || nrow(x) < 2L) {
    return(x)
  }
  out <- x[do.call(order, c(unname(as.list(x)), na.last = TRUE)), , drop = FALSE]
  rownames(out) <- NULL
  out
}

compare_rows <- function(actual, expected) {
  waldo::compare(
    actual, expected,
    x_arg = "actual", y_arg = "expected",
    tolerance = testthat::testthat_tolerance()
  )
}

# The SQL that ran, for the failure message: as run_mocked() rendered it, in
# the dialect of the connection it ran on, but pretty-printed, each mock CTE
# collapsed to one line, and cut short. The format is querytest-py's for
# assert_query_result() (querytest-py#75, querytest-r#79). If Python cannot
# collapse the mocks, the SQL is shown in full, as before; if it cannot be
# rendered at all, the message has no SQL.
rendered_for_failure <- function(sql, mocks, source_dialect, dots, max_lines = 30L) {
  target <- run_target(source_dialect, dots[["connection"]])
  rendered <- tryCatch(
    suppressWarnings(
      render_impl(
        sql, mocks, source_dialect, target,
        strict = FALSE, strict_translation = FALSE,
        select_cte = dots[["select_cte"]], call = NULL, pretty = TRUE,
        collapse_mocks = TRUE
      ),
      classes = "querytest_warning"
    ),
    error = function(e) NULL
  )
  if (is.null(rendered)) {
    return(NULL)
  }
  failure_sql_text(
    rendered$sql, rendered$collapsed, target, dots[["select_cte"]], max_lines
  )
}

# `sql` laid out for the failure message. `collapsed` says whether its mock
# rows were left out: if so, the excerpt does not run as shown, so the last
# line says where the full SQL is even when nothing was cut. The call it
# names is the one that gives the SQL in the dialect that ran: to_sql() for a
# translated query, with `select_cte`, which changes the statement, written
# out; render_mocked() for one that ran as written, whose `...` has it.
failure_sql_text <- function(sql, collapsed, target, select_cte, max_lines = 30L) {
  see <- if (is.null(target)) {
    "`render_mocked(..., pretty = TRUE)`"
  } else {
    paste0(
      "`to_sql(analyze(...), ", encodeString(target, quote = "\""),
      if (!is.null(select_cte)) {
        paste0(", select_cte = ", encodeString(select_cte, quote = "\""))
      },
      ", pretty = TRUE)`"
    )
  }
  lines <- strsplit(sql, "\n", fixed = TRUE)[[1L]]
  more <- length(lines) - max_lines
  paste(
    c(
      if (collapsed) {
        "The rewritten SQL that ran, with the mock rows left out:"
      } else {
        "The rewritten SQL that ran:"
      },
      utils::head(lines, max_lines),
      if (more > 0L) {
        paste0("... ", more, " more lines: see ", see, ".")
      } else if (collapsed) {
        paste0("For the full SQL, see ", see, ".")
      }
    ),
    collapse = "\n"
  )
}
