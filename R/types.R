# querytest_type(): the R form of a Python `QueryTestType` member
# (querytest-r#57). A mock_table() `types` entry is a type string, read in
# the source dialect, or one of these, which names a SQL type with no dialect
# and no parameters. In the pipeline it travels as a marker string, so that
# the named character vectors the rest of the code handles keep working; the
# bridge turns the marker into the enum member.

#' Name a SQL type for `mock_table()`, independent of the dialect
#'
#' A [mock_table()] `types` entry is usually a type string, such as `"DATE"`
#' or `"DECIMAL(18, 2)"`, read in the query's `source_dialect`. `querytest_type()`
#' names a type instead: the same type whatever the dialect. It is the R form
#' of a `QueryTestType` member in Python querytest (`QueryTestType.DATE` there
#' is `querytest_type("DATE")` here).
#'
#' The two differ where a dialect gives a type name its own meaning. In
#' BigQuery a `TIMESTAMP` is an instant, so with `source_dialect = "bigquery"`
#' the string `"TIMESTAMP"` becomes a `TIMESTAMPTZ` column, while
#' `querytest_type("TIMESTAMP")` stays a plain `TIMESTAMP`. In most dialects
#' the two agree.
#'
#' A `querytest_type()` carries no parameters: write `"DECIMAL(18, 2)"` or
#' `"VARCHAR(10)"` as a string.
#'
#' @section Writing it in `types`:
#' `types` is always a `list()`, so put it there, alone or beside type
#' strings:
#'
#' ```r
#' mock_table(orders, types = list(id = "INT", placed = querytest_type("DATE")))
#' ```
#'
#' Not in `c()`, which turns it into a plain string, read in the dialect
#' again. A `c()` that starts with a `querytest_type()` is an error that says
#' so, and [mock_table()] refuses a character vector. To add to a list of
#' types, join two lists, `c(types, list(placed = querytest_type("DATE")))`:
#' `c(types, placed = querytest_type("DATE"))` gives a list that holds the
#' plain string `"DATE"`, which nothing can detect.
#'
#' @section Type names:
#' The names are those of the installed querytest Python package (and so of
#' sqlglot, which it takes them from), upper case, one per SQL type, such as
#' `"INT"`, `"BIGINT"`, `"DOUBLE"`, `"DECIMAL"`, `"VARCHAR"`, `"TEXT"`,
#' `"BOOLEAN"`, `"DATE"`, `"TIME"`, `"TIMESTAMP"`, `"TIMESTAMPTZ"`,
#' `"INTERVAL"`, `"JSON"`, `"UUID"` and `"ARRAY"`. Any case is accepted. A name
#' is checked when the mock is used, not when `querytest_type()` is called,
#' so building one needs no Python; an unknown name is then a
#' `querytest_schema_type_error` that suggests the nearest names.
#'
#' @param name The name of a SQL type, such as `"DATE"`.
#' @return A `querytest_type` object, for the `types` of [mock_table()].
#' @export
#' @examples
#' querytest_type("DATE")
#' @examplesIf querytest_available()
#' render_mocked(
#'   "SELECT placed FROM orders",
#'   list(orders = mock_table(
#'     data.frame(placed = "2024-01-31"),
#'     types = list(placed = querytest_type("TIMESTAMP"))
#'   )),
#'   "bigquery"
#' )
querytest_type <- function(name) {
  call <- sys.call()
  if (!is.character(name) || length(name) != 1L || is.na(name) || !nzchar(trimws(name))) {
    qt_abort(
      "querytest_invalid_argument_error",
      "`name` must be a single SQL type name, such as \"DATE\".",
      call = call,
      argument = "name"
    )
  }
  name <- trimws(name)
  if (grepl("[^A-Za-z0-9_]", name)) {
    qt_abort(
      "querytest_invalid_argument_error",
      paste0(
        "`querytest_type()` names a type without parameters, and \"", name,
        "\" is not a type name. Write a type with parameters as a string in ",
        "`types`, such as \"DECIMAL(18, 2)\"."
      ),
      call = call,
      argument = "name"
    )
  }
  structure(toupper(name), class = "querytest_type")
}

#' @export
format.querytest_type <- function(x, ...) {
  paste0("querytest_type(\"", unclass(x), "\")")
}

#' @export
print.querytest_type <- function(x, ...) {
  writeLines(format(x))
  invisible(x)
}

#' @export
c.querytest_type <- function(...) {
  qt_abort(
    "querytest_invalid_schemas_error",
    paste0(
      "`c()` would turn a `querytest_type()` into a plain type string. Put it ",
      "in a `list()`: `list(id = \"INT\", placed = querytest_type(\"DATE\"))`."
    ),
    call = sys.call()
  )
}

# The marker a querytest_type() becomes inside the pipeline. \001 cannot
# start a type string a user writes.
type_marker_prefix <- "\001querytest_type:"

as_type_marker <- function(x) paste0(type_marker_prefix, unclass(x))

is_type_marker <- function(x) startsWith(x, type_marker_prefix)

type_marker_name <- function(x) substring(x, nchar(type_marker_prefix) + 1L)

# A `types` value as the user wrote it, for messages.
describe_type <- function(x) {
  ifelse(
    is_type_marker(x),
    paste0("querytest_type(\"", type_marker_name(x), "\")"),
    paste0("\"", x, "\"")
  )
}
