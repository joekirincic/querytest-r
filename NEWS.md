# querytest 0.0.0.9000

Development version. User-visible changes since the proof of concept.

## Types

* A column's SQL type now comes from its R class wherever its values cannot
  supply one. `Date`, `POSIXct`/`POSIXlt` and `bit64::integer64` columns, and
  empty mocks, need no `schemas`. Only a column that is entirely a bare `NA`
  still does; querytest lists every such column at once, as `table.column`.
* `POSIXct` values are written into the SQL on the UTC clock, on every
  machine, and round-trip as the same instant.
* A mock date-time column with no time zone, such as
  `as.POSIXct("2024-01-31 21:00:00")`, draws a `querytest_timezone_warning`,
  once per call, listing every such column as `table.column`. Its values
  were read in the machine's time zone, so the same fixture was a different
  instant on another machine, and a test could pass on a laptop and fail in
  CI with nothing to say why. Build the column with `tz = "UTC"`, or silence
  the warning by class (#45).
* `?render_mocked` now says that once DuckDB's ICU extension is loaded, its
  session time zone is the machine's, and what pinning it to UTC costs (#45).
* `run_mocked()`'s default connection runs in UTC, whatever the machine's
  time zone, as Python querytest's does, so a query that buckets or extracts
  from a `TIMESTAMPTZ` gives the same rows on every machine. R's duckdb does
  not bundle the ICU extension that holds the zone, so querytest pins it
  only when ICU is already installed; when a query makes DuckDB download ICU,
  the query runs again in UTC. A query that needs no ICU never loads it, and
  your own `connection` or `querytest.connection` factory keeps its zone
  (#58).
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
  `querytest.strict`, `querytest.strict_translation` and
  `querytest.connection`, a factory for the default DuckDB connection. See
  `?querytest_options`.
* The default DuckDB connection no longer prints duckdb's notice about where
  it keeps extensions and secrets, and no longer asks, in an interactive
  session, whether to create `~/.duckdb` (#44). Extensions still go where
  duckdb itself would put them: an existing `~/.duckdb`, a location set with
  `options(duckdb.home =)`, or a per-session temporary directory.
* Translation gaps produce one `querytest_translation_gap_warning` per
  `run_mocked()` call by default, in the words of Python querytest's
  `TranslationGapWarning`: where the query ran, the two dialects, and every
  gap by name. sqlglot's own translation warnings are translation gaps too.
  They no longer print to Python's stderr, and `strict_translation = TRUE`
  makes them errors. The class was `querytest_translation_warning` (#55).
* `to_sql()` no longer warns about translation gaps, as Python's
  `RewritePlan.to_sql()` does not: asking for another dialect by name is not
  a surprise. `translation_gaps()` lists them (#55).

## New functions and arguments

* `expect_query_result()`, a testthat expectation that compares a query's
  rows with the rows you expect.
* `pretty = TRUE` on `render_mocked()`, `to_sql()` and `run_mocked()` lays the
  rewritten SQL out one clause per line, for readable snapshots.

## Dialects

* `run_mocked()`'s `con` argument is now `connection`, and comes before
  `pretty`, as in Python querytest; the `querytest.con` option is now
  `querytest.connection`. `con =` (also through `expect_query_result()`) and
  a set `querytest.con` option are each a `querytest_invalid_argument_error`
  that names the replacement, rather than being ignored (#56).

* `run_mocked()` renders the query in the dialect of the database it runs
  on, worked out from the connection, and no longer takes `target_dialect`.
  With no `con` or a DuckDB connection, the query is translated to DuckDB;
  with an RSQLite connection, to SQLite; any other connection gets it in its
  `source_dialect`, untranslated, because a driver does not say which dialect
  its database speaks. A DuckDB `con` with a non-DuckDB `source_dialect` now
  translates, where it was an error, and `querytest_dialect_mismatch_error`
  is gone.
* `render_mocked()` no longer takes `target_dialect` or
  `strict_translation`: it returns the rewritten query in its
  `source_dialect`, which has no translation gaps. For the query in another
  dialect, such as the DuckDB SQL that `run_mocked()` runs, use
  `to_sql(analyze(sql, mocks, "postgres"), "duckdb")`.
* `expect_query_result()` no longer passes `target_dialect` on to
  `run_mocked()`.
* The arguments of `render_mocked()` and `run_mocked()` after
  `source_dialect`, and `pretty` in `to_sql()`, must be named, as they are
  keyword-only in Python querytest. An old call such as
  `render_mocked(sql, mocks, "postgres", "duckdb")` is a
  `querytest_invalid_argument_error` that says what to write instead, where
  it used to put `"duckdb"` into `schemas`. So is `target_dialect = ` by name,
  or a misspelt argument name, which gets a suggestion.

## Errors and diagnostics

* querytest-py's `InvalidArgumentError`, `InvalidMocksError`,
  `InvalidSchemasError` and `UnsupportedColumnError`, raised by releases
  after 0.2.0, arrive as `querytest_invalid_argument_error`,
  `querytest_invalid_mocks_error`, `querytest_invalid_schemas_error` and
  `querytest_unsupported_column_error`, not as `querytest_python_error`.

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

* `install_querytest()` installs the Python package from PyPI. Its `ref`
  argument is now `version`, a version number such as `"0.2.0"`, and git is
  no longer needed.
* querytest needs Python 3.12 or later. It needed 3.14.3.
* `install_querytest()` passes over a Python that cannot create a virtual
  environment, as the one that comes with Ubuntu often cannot, and goes on to
  the next one or to uv.
* When uv downloads Python for `install_querytest()`, the new interpreter is
  now found whatever the version of reticulate. With reticulate older than
  1.44.0 the install stopped with "none was found" straight after the
  download.
* To pick up the faster rendering and the integer division fix in an existing
  environment, rerun `install_querytest(force = TRUE)`.
* `install_querytest()` no longer installs Python's DuckDB, which the R
  package never used: queries run through the DuckDB R package. The Python
  environment is about 50 MiB smaller (#38).
* The first call in a session checks the version of the installed Python
  package. If it is too old, querytest tells you to rerun
  `install_querytest(force = TRUE)`; if it is newer than tested, it warns.
