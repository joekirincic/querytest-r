# Conditions signalled by querytest

Every error querytest signals inherits from `querytest_error`, so
`tryCatch(expr, querytest_error = function(e) ...)` catches all of them,
and `testthat::expect_error(expr, class = "querytest_mock_shape_error")`
targets one. The more specific classes are:

## Details

**From querytest's own checks** (the names of the Python exceptions):

- `querytest_missing_schema_error`: a column's type cannot be inferred:
  an entirely-`NA` logical column (a bare `NA`) that no
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
  `types` entry types, or a mock with no columns and no `types`. Every
  such column of the mocked tables is reported at once, with a
  `mock_table(df, types = list(...))` to start from and any `types` name
  spelled nearly like the column, and the `missing` field holds them as
  a data frame of `table` and `column`.

- `querytest_ambiguous_type_error`: a value cannot be written in SQL for
  the dialect rendered: a `NaN` rendered for SQLite (a SQLite
  `connection` in
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md),
  or `to_sql(plan, "sqlite")`).

- `querytest_mock_shape_error`: a mock's columns, or the names in its
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
  `types`, cannot be used:

  - a column or a `types` entry has no name, or two columns have the
    same name;

  - the mock has no rows, and two of its columns are one column in the
    source dialect (`x` and `X` on DuckDB);

  - `types` names none of the mock's columns, usually because they are
    another table's types. This is raised when the mock is rendered, and
    suggests the column that a nearly matching name was meant for. If
    only some names match no column, there is no error:
    [`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
    lists those in `ignored_types`.

  In the last two cases the `table` field holds the mock key, and
  `columns` the two columns or the `types` names.

- `querytest_unmocked_table_error`: with `strict = TRUE`, a mock key
  matched no table (an *unused mock*). The message suggests the table it
  was probably meant for, such as `analytics.orders` for `orders`.

- `querytest_unknown_cte_error`: `select_cte` names no top-level CTE.

- `querytest_unfaithful_translation_error`: with
  `strict_translation = TRUE`, a construct may not keep its meaning in
  the dialect
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
  translated the query to for its connection.

- `querytest_parse_error`: `sql` could not be parsed in
  `source_dialect`. The message, "`sql` could not be parsed as SQL:
  ...", gives the line and column.

- `querytest_multiple_statements_error`: `sql` holds more than one
  statement. querytest rewrites one; run setup statements yourself. A
  trailing `;` or comment does not count.

- `querytest_unsupported_statement_error`: `sql` is not a SELECT
  statement (with or without `WITH`, a set operation such as `UNION`, or
  `VALUES`) but, say, a `CREATE TABLE ... AS`, `INSERT`, `UPDATE` or
  `DELETE`. For `CREATE TABLE ... AS SELECT` or `INSERT ... SELECT`,
  pass that `SELECT` on its own.

- `querytest_mock_key_error`: a `mocks` key is not exactly one table
  name (`[catalog.][schema.]table`, quoting any part that is not a plain
  identifier), or two keys name the same table after normalization
  (`Orders` and `orders` in Postgres). It also carries
  `querytest_invalid_mocks_error`.

- `querytest_schema_type_error`: a
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
  `types` entry is not a SQL type.
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
  raises it for a `types` that is not a
  [`list()`](https://rdrr.io/r/base/list.html), and for an entry that is
  not a single string or a
  [`querytest_type()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_type.md).
  Any function that uses the mock raises it, with suggestions, for a
  string that is not a type in the source dialect or an unknown
  [`querytest_type()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_type.md)
  name, if the entry applies to a column. It also carries
  `querytest_invalid_schemas_error`.

- `querytest_mock_too_large_error`: a mock has more rows than the target
  engine can take. SQLite takes at most 500 rows in one mock, because a
  mock is written as one `UNION ALL` term per row and SQLite allows 500.

**From the R side:** (Python querytest raises `InvalidArgumentError`,
`InvalidMocksError`, `InvalidSchemasError` and `UnsupportedColumnError`
for the same mistakes, which arrive as the classes of the same names
below.)

- `querytest_invalid_mocks_error`: `mocks` is not a uniquely named list
  of data frames and
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)s,
  or
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
  was not given a data frame.

- `querytest_unsupported_column_error`: a mock column has a class
  querytest cannot send to SQL, such as a list-column or `difftime` (or
  an `integer64` column when bit64 is not installed).

- `querytest_invalid_schemas_error`: a
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
  `types` names a column twice, or has two names of which only one could
  apply because they are one column in the source dialect (`x` and `X`
  on DuckDB); or a
  [`querytest_type()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_type.md)
  was put in [`c()`](https://rdrr.io/r/base/c.html). Every
  `querytest_schema_type_error` is one too.

- `querytest_invalid_argument_error`: another argument is invalid: of
  the wrong type, an unknown dialect name, a `connection` that is not a
  live DBI connection, an argument the function does not have, or an
  argument or option that was renamed or removed (such as `con`, now
  `connection`, or `schemas`, now
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)),
  whose message names the replacement. Dialect and `connection` errors,
  and those for a removed argument, name the argument in an `argument`
  field.

- `querytest_passthrough_error`:
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
  with `connection = NULL` on a query that reads an unmocked table.

- `querytest_execution_error`: the database rejected the rewritten query
  in
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md),
  on any `connection`. The message is the database's own, with the
  internal mock CTE names translated back to your table names, plus a
  hint where querytest can give one (a column no mock has, a function
  from another dialect, a missing passthrough table, a value that cannot
  be cast). Fields: `sql` (the rewritten SQL that failed), `parent` (the
  driver's original condition) and `hint` (a character vector, possibly
  empty).

- `querytest_not_installed_error`: the Python side is not available. The
  message says why and what to do; see also
  [`querytest_available()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_available.md).
  The `parent` field holds reticulate's original error.
  [`querytest_sitrep()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_sitrep.md)
  reports which Python querytest uses and why.

- `querytest_python_error`: anything else Python raised. This usually
  means a bug in querytest; the condition's `python_traceback` field
  holds the Python traceback.

Conditions that came from Python carry the original exception name in a
`python_class` field.

## Version and setup errors

- `querytest_python_version_error`: the installed querytest Python
  package is older than this version of the R package supports, or lacks
  a function it needs, as a build from source may whatever its version
  number. The message says what to install; the `found` field holds the
  installed version and `supported` the range. You meet an older one
  only in a Python you manage yourself. (A version newer than tested is
  otherwise a warning: see
  [querytest_warning](https://joekirincic.github.io/querytest-r/dev/reference/querytest_warning.md).)

- `querytest_dependency_error`: an R package a function needs is not
  installed, such as testthat for
  [`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md).

## Catching them

    tryCatch(
      run_mocked(sql, mocks, "postgres", strict = TRUE),
      querytest_unmocked_table_error = function(e) {
        message("A mock key matched no table: ", conditionMessage(e))
      }
    )

## See also

Other querytest API:
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md),
[`dialects`](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md),
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md),
[`querytest_options`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md),
[`querytest_warning`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_warning.md),
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md),
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
