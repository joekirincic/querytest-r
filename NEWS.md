# querytest 0.0.0.9000

Development version. User-visible changes since the proof of concept.

## Types

* A column's SQL type now comes from its R class wherever its values cannot
  supply one. `Date`, `POSIXct`/`POSIXlt` and `bit64::integer64` columns, and
  empty mocks, need no `schemas`. Only a column that is entirely a bare `NA`
  still does; querytest lists every such column at once, as `table.column`.
* `POSIXct` values are written into the SQL on the UTC clock, on every
  machine, and round-trip as the same instant.
* `POSIXct` fractional seconds are rounded to the nearest microsecond.
  They were truncated, which sent about half of all such values one
  microsecond low (#39).
* `schemas` accepts full type strings, such as `DECIMAL(18,2)`,
  `VARCHAR(10)` and `INT[]`.
* `integer64` mock columns are supported, as exact `BIGINT`s.
* A double column containing `NaN` or `Inf` becomes `DOUBLE`.

## Defaults and options

* `strict` defaults to `TRUE`, unlike in Python querytest. A mock that
  matches no table, or a `schemas` entry that matches no mock, is an error.
  Pass `strict = FALSE`, or set `options(querytest.strict = FALSE)`, to allow
  shared lists.
* New options for project-wide defaults: `querytest.source_dialect`,
  `querytest.strict`, `querytest.strict_translation` and `querytest.con`, a
  factory for the default DuckDB connection. See `?querytest_options`.
* Translation gaps produce one `querytest_translation_warning` per call,
  listing every gap, by default. sqlglot's own translation warnings are now
  translation gaps too. They no longer print to Python's stderr, and
  `strict_translation = TRUE` makes them errors.

## New functions and arguments

* `expect_query_result()`, a testthat expectation that compares a query's
  rows with the rows you expect.
* `pretty = TRUE` on `render_mocked()`, `to_sql()` and `run_mocked()` lays the
  rewritten SQL out one clause per line, for readable snapshots.

## Errors and diagnostics

* Database errors from `run_mocked()` are `querytest_execution_error`s. They
  carry the rewritten SQL (`sql`), the driver's error (`parent`) and, where a
  reliable one exists, a `hint`. Internal CTE names in the message are
  translated back to your table names.
* Dialect names are validated, with a suggestion for a near miss.
  `?render_mocked` lists them.
* An unused mock suggests the table name it was probably meant for, such as
  `analytics.orders` for `orders`. `analyze()`'s printout shows unused
  `schemas` entries and these suggestions.
* SQL with more than one statement is a `querytest_multiple_statements_error`.

## Translation

* Chained integer division (`a / b / c`) translated to DuckDB is integer
  division at every level. Only the last `/` was, so the query could return
  wrong numbers with no translation gap reported.

## Large mocks

* Rendering a large mock is much faster and uses much less memory, with the
  same SQL as before: 10,000 rows of seven columns render in about 0.16 s
  from R, where they took about 1.6 s (#41).
* Mocks are meant to be small. A mock of 100,000 rows or more now draws a
  `querytest_large_mock_warning`; the SQL is still rendered (#41).
* A mock of more than 500 rows for a SQLite target is a
  `querytest_mock_too_large_error` that names the mock. SQLite cannot take
  more in one mock, and its own error says neither which mock nor why (#41).

## Installation

* `install_querytest()` and the `querytest.envname` option are gone: there is
  nothing to install. querytest tells reticulate what it needs with
  `reticulate::py_require()`, and reticulate sets Python up on first use. This
  needs reticulate 1.44.0 or later: earlier ones do not work with current uv.
* If you have chosen a Python yourself, querytest now uses that one. If the
  Python package is not in it, the error says which Python it is and what to
  do. See `?querytest_available`.
* If Python is already running without the querytest Python package when
  querytest is loaded, `library(querytest)` still works, with a
  `querytest_not_installed_warning` that says what to do.
* reticulate still uses the `r-querytest` environment `install_querytest()`
  made. Remove it with `reticulate::virtualenv_remove("r-querytest")`.
* querytest needs Python 3.12 or later. It needed 3.14.3.
* The first call in a session checks the version of the Python package. An
  older one than querytest needs is an error, and a newer one than it was
  tested with is a warning.
