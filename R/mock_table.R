# mock_table(): a mock's rows with the column types they need
# (querytest-r#107), the R form of Python's `mock_table()`. Types travel with
# the mock they describe, so there is no second list keyed by the same table
# names to fall out of step with `mocks`. Building one needs no Python: the
# types are matched to the columns, and checked, when the mock is used.

#' Attach column types to a mock's rows
#'
#' Most mocks need no types: a column's SQL type comes from its values, or
#' from its R class (see "Mocks and types" in [render_mocked()]). Wrap a data
#' frame in `mock_table()` only for a column whose type cannot be inferred
#' (an entirely-`NA` logical column), for an exact type (`DECIMAL(12, 2)`,
#' `TIMESTAMPTZ`, `VARCHAR(10)`), or for a mock with no rows and no
#' columns, whose columns come from `types`. Use the result as a value of `mocks`, beside
#' plain data frames:
#'
#' ```r
#' run_mocked(
#'   sql,
#'   mocks = list(
#'     "crm.customers" = customers,
#'     "sales.orders"  = mock_table(orders, types = list(amount = "DECIMAL(12,2)"))
#'   ),
#'   source_dialect = "postgres"
#' )
#' ```
#'
#' @section Which columns `types` types:
#' The data frame decides which columns the mock has. `types` gives types
#' for those columns, and its entries for other columns are ignored, so the
#' types of a whole table can be passed for a mock that fills in only a few
#' of its columns. [analyze()] lists the ignored names in `ignored_types`.
#'
#' A `types` name types the column the query would resolve it to in the
#' source dialect. In order of preference, a name matches:
#'
#' 1. the column written the same way;
#' 2. the column the name resolves to when read bare, folded as the dialect
#'    folds column names: on Postgres `Amount` is `amount`, on Snowflake
#'    `AMOUNT` is `amount`, and on MySQL, Doris, StarRocks and SingleStore,
#'    whose column names ignore case, any spelling matches. A name written in
#'    double quotes, `'"Amount"'`, keeps its case where the dialect keeps a
#'    quoted name's case;
#' 3. the column whose exact name it is, as `information_schema` lists names:
#'    on Postgres `createdAt` types the column `'"createdAt"'`.
#'
#' Each name types at most one column, and each column takes at most one
#' name. Two names of which only one could apply (`x` and `X` on DuckDB) are
#' a `querytest_invalid_schemas_error`.
#'
#' Two things are errors only when the mock is rendered (by
#' [render_mocked()], [run_mocked()], [to_sql()] or [expect_query_result()])
#' for a query that reads it; [analyze()] does not raise them:
#'
#' * `types` names none of the data frame's columns: a
#'   `querytest_mock_shape_error`, since it is most likely another table's
#'   types. [analyze()] lists the names in `ignored_types` instead.
#' * An entirely-`NA` logical column with no type: a
#'   `querytest_missing_schema_error`, which names a `types` entry spelled
#'   nearly like the column, if there is one.
#'
#' A type string that is not a SQL type in the source dialect, for a name
#' that applies, is a `querytest_schema_type_error` wherever the mock is
#' used, [analyze()] and [translation_gaps()] included, as in Python
#' querytest. An entry that applies to no column is never read, so it may
#' hold a type querytest cannot read, such as a Postgres enum.
#'
#' @section A mock with no rows or no columns:
#' A data frame with neither rows nor columns, `data.frame()`, takes its
#' columns from `types`, all of them, in order:
#' `mock_table(data.frame(), types = list(id = "INT", status = "TEXT"))`.
#' A data frame with columns and no rows keeps its own columns, typed from
#' their R classes where `types` does not type them. Two of them that are
#' one column in the source dialect, such as `x` and `X` on DuckDB, are a
#' `querytest_mock_shape_error`; with even one row both are rendered, and
#' DuckDB returns the second as `X_1`.
#'
#' A data frame with rows and no columns, such as
#' `data.frame(row.names = 1:3)`, has no column for `types` to type, as rows
#' of empty dicts have none in Python querytest: rendering it is a
#' `querytest_mock_shape_error`, and [analyze()] lists its `types` names in
#' `ignored_types`.
#'
#' @section A registry of types:
#' querytest keeps no registry of its own. A list of types for many tables is
#' an ordinary list of `types` lists, looked up per mock:
#'
#' ```r
#' warehouse <- list(
#'   "sales.orders" = list(id = "BIGINT", amount = "DECIMAL(12,2)", status = "TEXT")
#' )
#' mock_table(orders, types = warehouse[["sales.orders"]])
#' ```
#'
#' @param df The mock's rows: a data frame (tibbles and data.tables work
#'   too), as for a value of `mocks`. It may have no rows, or, with no rows
#'   and `types` giving the columns, no columns either.
#' @param types Column types, as a named `list()` with one entry per column:
#'   a type string read in the query's `source_dialect`, such as
#'   `"DECIMAL(18, 2)"`, `"TIMESTAMPTZ"`, `"INT[]"` or
#'   `"STRUCT(a INT)"` (rendered as written, any case), or a
#'   [querytest_type()], which names a type the same way in every dialect.
#'   Always a `list()`, never `c()`: `c()` turns a `querytest_type()` into a
#'   plain string without a word when it is not first, so a character vector
#'   is an error that shows the `list()` to write. A bare `"DECIMAL"` takes
#'   the engine's default precision, which on DuckDB is `DECIMAL(18,3)` and
#'   rounds `0.0001` to `0`: give the precision and scale for money.
#' @return A `querytest_mock_table`, to use as a value of `mocks`: a list
#'   holding the data frame as `rows` and the types as `types`.
#' @family querytest API
#' @export
#' @examples
#' mock_table(
#'   data.frame(id = 1:2, amount = c("10.50", "5")),
#'   types = list(amount = "DECIMAL(12, 2)")
#' )
#' @examplesIf querytest_available()
#' orders <- data.frame(customer = c(1L, 1L), amount = c("10.50", "5"))
#' run_mocked(
#'   "SELECT customer, SUM(amount) AS total FROM orders GROUP BY customer",
#'   list(orders = mock_table(orders, types = list(amount = "DECIMAL(12, 2)"))),
#'   "postgres"
#' )
mock_table <- function(df, types = NULL) {
  call <- sys.call()
  if (inherits(df, "querytest_mock_table")) {
    qt_abort(
      "querytest_invalid_mocks_error",
      paste0(
        "`mock_table()` was given a `mock_table()` as its data frame. Give the ",
        "data frame it was made from, with all of the types in one `types`: ",
        "`mock_table(df, types = c(table$types, list(...)))`."
      ),
      call = call
    )
  }
  if (!is.data.frame(df)) {
    qt_abort(
      "querytest_invalid_mocks_error",
      paste0(
        "`df` must be a data frame of the mock's rows, not ", describe_obj(df),
        "."
      ),
      call = call
    )
  }
  structure(
    list(rows = df, types = check_types(types, call)),
    class = "querytest_mock_table"
  )
}

# `types` as given, checked for what can be checked without the source
# dialect: a named list() of single type strings and querytest_type()s.
check_types <- function(types, call = NULL) {
  if (is.null(types)) {
    return(list())
  }
  if (!is.list(types) || is.data.frame(types) || inherits(types, "querytest_type")) {
    qt_abort(
      c("querytest_schema_type_error", "querytest_invalid_schemas_error"),
      paste0(
        "`types` must be a named `list()` of column types, not ",
        describe_obj(types), ".", list_form_hint(types)
      ),
      call = call
    )
  }
  cols <- names(types)
  if (length(types) && (is.null(cols) || anyNA(cols) || any(cols == ""))) {
    qt_abort(
      "querytest_mock_shape_error",
      paste0(
        "Every entry of `types` must be named with its column name, e.g. ",
        "`list(id = \"INT\", placed = querytest_type(\"DATE\"))`."
      ),
      call = call
    )
  }
  dups <- unique(cols[duplicated(cols)])
  if (length(dups)) {
    qt_abort(
      "querytest_invalid_schemas_error",
      paste0(
        "`types` names column(s) more than once: ", quoted(dups),
        ". Keep only one of each."
      ),
      call = call
    )
  }
  for (col in cols) {
    v <- types[[col]]
    if (!inherits(v, "querytest_type") &&
        !(is.character(v) && length(v) == 1L && !is.na(v) && nzchar(trimws(v)))) {
      qt_abort(
        c("querytest_schema_type_error", "querytest_invalid_schemas_error"),
        paste0(
          "`types` column ", quoted(col), ": ", describe_obj_value(v),
          " is not a SQL type. Give a `querytest_type()` or a type string in ",
          "the query's source dialect, such as \"DECIMAL(18, 2)\"."
        ),
        call = call,
        column = col
      )
    }
  }
  types
}

# For a `types` given as a character vector (usually `c()`), the list() to
# write instead, with the caller's own column names and types. c() has
# already turned any querytest_type() in it into a plain string, which no
# one can tell apart from a string written as one, so the hint says to wrap
# those again rather than showing them as they now are.
list_form_hint <- function(types) {
  cols <- names(types)
  # With an entry left unnamed there is no list() to copy: show the form.
  if (!is.character(types) || length(types) == 0L || is.null(cols) ||
      anyNA(cols) || any(cols == "")) {
    return(paste0(
      " Write it as `types = list(id = \"INT\", placed = querytest_type(\"DATE\"))`, ",
      "each entry named with its column."
    ))
  }
  entries <- paste0(r_name(cols), " = ", describe_type(unname(types)), collapse = ", ")
  paste0(
    " Write `types = list(", entries, ")`, and wrap again in ",
    "`querytest_type()` any entry you meant as one: `c()` has already turned ",
    "each `querytest_type()` in it into a plain type string, read in the ",
    "dialect."
  )
}

describe_obj_value <- function(v) {
  if (is.character(v) && length(v) == 1L && !is.na(v)) {
    paste0("\"", v, "\"")
  } else if (is.atomic(v) && length(v) == 1L) {
    format(v)
  } else {
    describe_obj(v)
  }
}

#' @export
format.querytest_mock_table <- function(x, ...) {
  df <- x$rows
  types <- x$types
  shown <- if (length(types)) {
    paste0(
      "types = list(",
      paste0(r_name(names(types)), " = ", vapply(types, format_type, ""), collapse = ", "),
      ")"
    )
  } else {
    "no types"
  }
  c(
    paste0(
      "<querytest_mock_table> ", nrow(df), " row", if (nrow(df) != 1L) "s",
      ", ", ncol(df), " column", if (ncol(df) != 1L) "s"
    ),
    paste0("  ", shown)
  )
}

#' @export
print.querytest_mock_table <- function(x, ...) {
  writeLines(format(x, ...))
  if (ncol(x$rows) > 0L) {
    print(x$rows, ...)
  }
  invisible(x)
}

# A `types` value as the user wrote it.
format_type <- function(v) {
  if (inherits(v, "querytest_type")) format(v) else paste0("\"", v, "\"")
}

is_mock_table <- function(x) inherits(x, "querytest_mock_table")

# Split `mocks` into the data frames and the types of each mock, the types as
# named character vectors in which a querytest_type() travels as a marker
# string (R/types.R). Mocks with no types get NULL.
split_mocks <- function(mocks) {
  rows <- lapply(mocks, function(m) if (is_mock_table(m)) m$rows else m)
  types <- lapply(mocks, function(m) {
    if (!is_mock_table(m) || length(m$types) == 0L) {
      return(NULL)
    }
    vapply(m$types, function(v) {
      if (inherits(v, "querytest_type")) as_type_marker(v) else v
    }, character(1))
  })
  list(rows = rows, types = types)
}
