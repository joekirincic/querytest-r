# Changelog

## querytest 0.1.1

- querytest now needs Python querytest 0.3.0 or later, and is tested
  with 0.3.x. Version 0.1.0 warned on the first call of every session
  that Python querytest 0.3.0, which reticulate installs today, was
  newer than it had been tested with. An environment reticulate manages
  needs nothing from you; in a Python you manage, run
  `reticulate::py_install("querytest>=0.3.0")`
  ([\#91](https://github.com/joekirincic/querytest-r/issues/91)).
- A mock column you refer to as `"OrderId"` in Postgres or Snowflake can
  be mocked: write the double quotes in the mock’s column name too.
  [`vignette("querytest")`](https://joekirincic.github.io/querytest-r/articles/querytest.md)
  said it could not be.
- The README installs the latest release, with
  `pak::pak("joekirincic/querytest-r@*release")`, and says how to get
  the development version.

## querytest 0.1.0

First release. The changes below are relative to the proof of concept,
for anyone who installed that from GitHub.

### Documentation

- [`?dialects`](https://joekirincic.github.io/querytest-r/reference/dialects.md)
  says how well each dialect is supported: run as written, checked
  against the engine (Postgres), checked against the documentation
  (Snowflake, BigQuery, Redshift) or translated only (every other
  dialect, including SQL Server and Databricks), with the known problems
  for each and what to do about them. The getting-started vignette
  points to it.
  ([\#81](https://github.com/joekirincic/querytest-r/issues/81))

### Types

- A column’s SQL type now comes from its R class wherever its values
  cannot supply one. `Date`, `POSIXct`/`POSIXlt` and
  [`bit64::integer64`](https://bit64.r-lib.org/reference/bit64-package.html)
  columns, and empty mocks, need no `schemas`. Only a column that is
  entirely a bare `NA` still does; querytest lists every such column at
  once, as `table.column`.
- `POSIXct` values are written into the SQL on the UTC clock, on every
  machine, and round-trip as the same instant. Python querytest types
  its aware `datetime` as `TIMESTAMPTZ` instead, because DuckDB’s Python
  driver returns a `TIMESTAMP` without a zone;
  [`?render_mocked`](https://joekirincic.github.io/querytest-r/reference/render_mocked.md)
  and `docs/adr/0004-datetime-mock-types-differ-from-python.md` explain.
- A double column is a `DOUBLE`, with or without values, as a Python
  `float` is in Python querytest. It was a bare decimal literal, which
  DuckDB reads as a `DECIMAL`, so `0.1 * 3` was decimal arithmetic.
- A mock date-time column with no time zone, such as
  `as.POSIXct("2024-01-31 21:00:00")`, draws a
  `querytest_timezone_warning`, once per call, listing every such column
  as `table.column`. Its values were read in the machine’s time zone, so
  the same fixture was a different instant on another machine, and a
  test could pass on a laptop and fail in CI with nothing to say why.
  Build the column with `tz = "UTC"`, or silence the warning by class
  ([\#45](https://github.com/joekirincic/querytest-r/issues/45)).
- [`?render_mocked`](https://joekirincic.github.io/querytest-r/reference/render_mocked.md)
  now says that once DuckDB’s ICU extension is loaded, its session time
  zone is the machine’s, and what pinning it to UTC costs
  ([\#45](https://github.com/joekirincic/querytest-r/issues/45)).
- [`run_mocked()`](https://joekirincic.github.io/querytest-r/reference/run_mocked.md)’s
  default connection runs in UTC, whatever the machine’s time zone, as
  Python querytest’s does, so a query that buckets or extracts from a
  `TIMESTAMPTZ` gives the same rows on every machine. R’s duckdb does
  not bundle the ICU extension that holds the zone, so querytest pins it
  only when ICU is already installed; when a query makes DuckDB download
  ICU, the query runs again in UTC. A query that needs no ICU never
  loads it, and your own `connection` or `querytest.connection` factory
  keeps its zone
  ([\#58](https://github.com/joekirincic/querytest-r/issues/58)).
- `POSIXct` fractional seconds are rounded to the nearest microsecond.
  They were truncated, which sent about half of all such values one
  microsecond low
  ([\#39](https://github.com/joekirincic/querytest-r/issues/39)).
- `schemas` accepts full type strings, such as `DECIMAL(18,2)`,
  `VARCHAR(10)` and `INT[]`.
- `integer64` mock columns are supported, as exact `BIGINT`s.

### Defaults and options

- `strict` defaults to `TRUE`, as it now does in Python querytest. A
  mock that matches no table, or a `schemas` entry that matches no mock,
  is an error. Pass `strict = FALSE`, or set
  `options(querytest.strict = FALSE)`, to allow shared lists.
- New options for project-wide defaults: `querytest.source_dialect`,
  `querytest.strict`, `querytest.strict_translation` and
  `querytest.connection`, a factory for the default DuckDB connection.
  See
  [`?querytest_options`](https://joekirincic.github.io/querytest-r/reference/querytest_options.md).
- The default DuckDB connection no longer prints duckdb’s notice about
  where it keeps extensions and secrets, and no longer asks, in an
  interactive session, whether to create `~/.duckdb`
  ([\#44](https://github.com/joekirincic/querytest-r/issues/44)).
  Extensions still go where duckdb itself would put them: an existing
  `~/.duckdb`, a location set with `options(duckdb.home =)`, or a
  per-session temporary directory.
- Translation gaps produce one `querytest_translation_gap_warning` per
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/reference/run_mocked.md)
  call by default, in the words of Python querytest’s
  `TranslationGapWarning`: where the query ran, the two dialects, and
  every gap by name. sqlglot’s own translation warnings are translation
  gaps too. They no longer print to Python’s stderr, and
  `strict_translation = TRUE` makes them errors. The class was
  `querytest_translation_warning`
  ([\#55](https://github.com/joekirincic/querytest-r/issues/55)).
- [`to_sql()`](https://joekirincic.github.io/querytest-r/reference/to_sql.md)
  no longer warns about translation gaps, as Python’s
  `RewritePlan.to_sql()` does not: asking for another dialect by name is
  not a surprise.
  [`translation_gaps()`](https://joekirincic.github.io/querytest-r/reference/translation_gaps.md)
  lists them
  ([\#55](https://github.com/joekirincic/querytest-r/issues/55)).

### New functions and arguments

- [`run_mocked()`](https://joekirincic.github.io/querytest-r/reference/run_mocked.md)
  takes bind parameters, `params`, after `connection`, as in Python
  querytest: passed unchanged to
  [`DBI::dbGetQuery()`](https://dbi.r-dbi.org/reference/dbGetQuery.html),
  with the placeholders translated with the rest of the query. duckdb’s
  R driver binds by position only, so on DuckDB use positional
  placeholders and an unnamed list; a named list there gets a hint
  saying so.

- [`querytest_type()`](https://joekirincic.github.io/querytest-r/reference/querytest_type.md)
  names a SQL type for `schemas` independently of the dialect, as a
  `QueryTestType` member does in Python querytest:
  `schemas = list(orders = list(placed = querytest_type("TIMESTAMP")))`.
  A type string is read in `source_dialect`, so with BigQuery
  `"TIMESTAMP"` is an instant (`TIMESTAMPTZ`), while
  `querytest_type("TIMESTAMP")` stays a plain `TIMESTAMP`. It takes no
  parameters; write `"DECIMAL(18, 2)"` as a string
  ([\#57](https://github.com/joekirincic/querytest-r/issues/57)).

- [`expect_query_result()`](https://joekirincic.github.io/querytest-r/reference/expect_query_result.md),
  a testthat expectation that compares a query’s rows with the rows you
  expect. `ignore_row_order = TRUE` compares the rows in any order, and
  `ignore_col_order = TRUE` matches the columns by name in any order; a
  failure where only an order differs says so
  ([\#50](https://github.com/joekirincic/querytest-r/issues/50)).

- `pretty = TRUE` on
  [`render_mocked()`](https://joekirincic.github.io/querytest-r/reference/render_mocked.md),
  [`to_sql()`](https://joekirincic.github.io/querytest-r/reference/to_sql.md)
  and
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/reference/run_mocked.md)
  lays the rewritten SQL out one clause per line, for readable
  snapshots.

### Dialects

- [`run_mocked()`](https://joekirincic.github.io/querytest-r/reference/run_mocked.md)’s
  `con` argument is now `connection`, and comes before `pretty`, as in
  Python querytest; the `querytest.con` option is now
  `querytest.connection`. `con =` (also through
  [`expect_query_result()`](https://joekirincic.github.io/querytest-r/reference/expect_query_result.md))
  and a set `querytest.con` option are each a
  `querytest_invalid_argument_error` that names the replacement, rather
  than being ignored
  ([\#56](https://github.com/joekirincic/querytest-r/issues/56)).

- [`run_mocked()`](https://joekirincic.github.io/querytest-r/reference/run_mocked.md)
  renders the query in the dialect of the database it runs on, worked
  out from the connection, and no longer takes `target_dialect`. With no
  `con` or a DuckDB connection, the query is translated to DuckDB; with
  an RSQLite connection, to SQLite; any other connection gets it in its
  `source_dialect`, untranslated, because a driver does not say which
  dialect its database speaks. A DuckDB `con` with a non-DuckDB
  `source_dialect` now translates, where it was an error, and
  `querytest_dialect_mismatch_error` is gone.

- [`render_mocked()`](https://joekirincic.github.io/querytest-r/reference/render_mocked.md)
  no longer takes `target_dialect` or `strict_translation`: it returns
  the rewritten query in its `source_dialect`, which has no translation
  gaps. For the query in another dialect, such as the DuckDB SQL that
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/reference/run_mocked.md)
  runs, use `to_sql(analyze(sql, mocks, "postgres"), "duckdb")`.

- [`expect_query_result()`](https://joekirincic.github.io/querytest-r/reference/expect_query_result.md)
  no longer passes `target_dialect` on to
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/reference/run_mocked.md).

- The arguments of
  [`render_mocked()`](https://joekirincic.github.io/querytest-r/reference/render_mocked.md)
  and
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/reference/run_mocked.md)
  after `source_dialect`, and `pretty` in
  [`to_sql()`](https://joekirincic.github.io/querytest-r/reference/to_sql.md),
  must be named, as they are keyword-only in Python querytest. An old
  call such as `render_mocked(sql, mocks, "postgres", "duckdb")` is a
  `querytest_invalid_argument_error` that says what to write instead,
  where it used to put `"duckdb"` into `schemas`. So is
  `target_dialect =` by name, or a misspelt argument name, which gets a
  suggestion.

### Errors and diagnostics

- SQLite’s errors (“no such column”, “no such function”, “no such
  table”) get the same hints as DuckDB’s and Postgres’s.

- An unknown dialect name reads as in Python querytest:
  “`source_dialect` is”pg”, which is not a dialect name querytest knows.
  Did you mean “postgres”? The accepted names are listed in
  [`?querytest::dialects`](https://joekirincic.github.io/querytest-r/reference/dialects.md).”
  An unknown setting after the comma, as in `"duckdb, bogus = 1"`, is
  now a `querytest_invalid_argument_error` quoting the parser, where it
  was a `querytest_python_error`. A missing `source_dialect` is worded
  as in Python too.

- SQL that cannot be parsed is a `querytest_parse_error` worded as in
  querytest-py after 0.2.0: “`sql` could not be parsed as postgres SQL:
  …”, with the line and column
  ([\#49](https://github.com/joekirincic/querytest-r/issues/49)).

- A `schemas` column the mock does not have names the column, suggests
  the mock column it was probably meant for, and lists the mock’s
  columns, in place of a Python list
  ([\#49](https://github.com/joekirincic/querytest-r/issues/49)).

- A mock with no columns
  ([`data.frame()`](https://rdrr.io/r/base/data.frame.html)) says so; it
  used to say the mock had zero rows
  ([\#49](https://github.com/joekirincic/querytest-r/issues/49)).

- A function DuckDB or SQLite lacks after translation, such as
  Snowflake’s `RATIO_TO_REPORT`, gets a hint that querytest could not
  translate it and that a `connection` to a database of the source
  dialect runs it as written; it used to ask whether `sql` was really in
  the source dialect
  ([\#49](https://github.com/joekirincic/querytest-r/issues/49)).

- A DuckDB extension that cannot be downloaded (`icu` for time zones and
  `current_date`, `json` for JSON) gets a hint naming it and what to do
  ([\#48](https://github.com/joekirincic/querytest-r/issues/48)).

- Errors and warnings from
  [`expect_query_result()`](https://joekirincic.github.io/querytest-r/reference/expect_query_result.md)
  name
  [`expect_query_result()`](https://joekirincic.github.io/querytest-r/reference/expect_query_result.md),
  not the
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/reference/run_mocked.md)
  call inside it
  ([\#49](https://github.com/joekirincic/querytest-r/issues/49)).

- A new `querytest_bigint_precision_warning` says when a result has
  double columns beyond 2^53 while a mock the query uses holds
  `integer64` values that large: the default connection returns `BIGINT`
  as doubles, which round such values
  ([\#49](https://github.com/joekirincic/querytest-r/issues/49)).

- querytest-py’s `InvalidArgumentError`, `InvalidMocksError`,
  `InvalidSchemasError` and `UnsupportedColumnError`, raised by releases
  after 0.2.0, arrive as `querytest_invalid_argument_error`,
  `querytest_invalid_mocks_error`, `querytest_invalid_schemas_error` and
  `querytest_unsupported_column_error`, not as `querytest_python_error`.

- querytest-py’s `UnsupportedStatementError`, raised by releases after
  0.2.0 when `sql` is not a SELECT statement (such as
  `CREATE TABLE ... AS`, `INSERT`, `UPDATE` or `DELETE`), arrives as
  `querytest_unsupported_statement_error`, not as
  `querytest_python_error`.

- Database errors from
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/reference/run_mocked.md)
  are `querytest_execution_error`s. They carry the rewritten SQL
  (`sql`), the driver’s error (`parent`) and, where a reliable one
  exists, a `hint`. Internal CTE names in the message are translated
  back to your table names.

- Dialect names are validated, with a suggestion for a near miss.
  [`?render_mocked`](https://joekirincic.github.io/querytest-r/reference/render_mocked.md)
  lists them.

- An unused mock suggests the table name it was probably meant for, such
  as `analytics.orders` for `orders`.
  [`analyze()`](https://joekirincic.github.io/querytest-r/reference/analyze.md)’s
  printout shows unused `schemas` entries and these suggestions.

- SQL with more than one statement is a
  `querytest_multiple_statements_error`.

### Translation

- Chained integer division (`a / b / c`) translated to DuckDB is integer
  division at every level. Only the last `/` was, so the query could
  return wrong numbers with no translation gap reported.

### Large mocks

- Rendering a large mock is much faster and uses much less memory, with
  the same SQL as before: 10,000 rows of seven columns render in about
  0.16 s from R, where they took about 1.6 s
  ([\#41](https://github.com/joekirincic/querytest-r/issues/41)).
- Mocks are meant to be small. A mock of 100,000 rows or more now draws
  a `querytest_large_mock_warning`; the SQL is still rendered
  ([\#41](https://github.com/joekirincic/querytest-r/issues/41)).
- A mock of more than 500 rows for a SQLite target is a
  `querytest_mock_too_large_error` that names the mock. SQLite cannot
  take more in one mock, and its own error says neither which mock nor
  why ([\#41](https://github.com/joekirincic/querytest-r/issues/41)).

### Installation

- `install_querytest()` and the `querytest.envname` option are gone:
  there is nothing to install. querytest tells reticulate what it needs
  with
  [`reticulate::py_require()`](https://rstudio.github.io/reticulate/reference/py_require.html),
  and reticulate sets Python up on first use. This needs reticulate
  1.44.0 or later: earlier ones do not work with current uv.
- If you have chosen a Python yourself, querytest now uses that one. If
  the Python package is not in it, the error says which Python it is and
  what to do. See
  [`?querytest_available`](https://joekirincic.github.io/querytest-r/reference/querytest_available.md).
- If Python is already running without the querytest Python package when
  querytest is loaded,
  [`library(querytest)`](https://joekirincic.github.io/querytest-r/)
  still works, with a `querytest_not_installed_warning` that says what
  to do.
- reticulate still uses the `r-querytest` environment
  `install_querytest()` made. Remove it with
  `reticulate::virtualenv_remove("r-querytest")`.
- [`querytest_sitrep()`](https://joekirincic.github.io/querytest-r/reference/querytest_sitrep.md)
  reports which Python querytest uses and why, and the versions that
  decide what a query rewrites to and returns: the querytest Python
  package (beside the range this R package supports), sqlglot, and
  DuckDB. It is specific to the R wrapper and has no Python counterpart
  ([\#46](https://github.com/joekirincic/querytest-r/issues/46),
  [\#47](https://github.com/joekirincic/querytest-r/issues/47)).
- sqlglot, which does querytest’s parsing and translation, changes
  results as well as formatting between versions, and querytest only
  sets a minimum.
  [`?querytest_available`](https://joekirincic.github.io/querytest-r/reference/querytest_available.md)
  now shows how to hold it still for a project or CI, with
  `reticulate::py_require("sqlglot==<version>")` before Python starts
  ([\#47](https://github.com/joekirincic/querytest-r/issues/47)).
- querytest needs Python 3.12 or later. It needed 3.14.3.
- The first call in a session checks the version of the Python package.
  An older one than querytest needs is an error, and a newer one than it
  was tested with is a warning.

### Documentation

- [`vignette("testing-sql")`](https://joekirincic.github.io/querytest-r/articles/testing-sql.md)
  has a GitHub Actions recipe for Linux, macOS and Windows (with
  `REQUIRE_QUERYTEST` and a cache of reticulate’s downloads), an example
  testing a dbplyr pipeline against the same pipeline in memory, and a
  section on what a passing test does not tell you: that the warehouse
  still has the mocked columns, that every dialect difference is known,
  that column names match production (Snowflake upper-cases unquoted
  aliases), and anything that depends on today’s date
  ([\#51](https://github.com/joekirincic/querytest-r/issues/51)).
- [`?querytest_available`](https://joekirincic.github.io/querytest-r/reference/querytest_available.md)
  says which hosts the first call needs, and what to do on an offline or
  locked-down machine
  ([\#51](https://github.com/joekirincic/querytest-r/issues/51)).
- The vignettes show the notice duckdb now prints when a session first
  opens a database, and the failure hint
  [`expect_query_result()`](https://joekirincic.github.io/querytest-r/reference/expect_query_result.md)
  gives now
  ([\#51](https://github.com/joekirincic/querytest-r/issues/51)).
- The README no longer calls the package a proof of concept
  ([\#51](https://github.com/joekirincic/querytest-r/issues/51)).
- A new help topic,
  [`?dialects`](https://joekirincic.github.io/querytest-r/reference/dialects.md),
  lists the dialect names and the settings a name can carry, in
  querytest’s words; the arguments that take a dialect are described as
  “a dialect name such as”postgres”, “bigquery” or “snowflake”,
  optionally followed by settings”, as in Python querytest.
  [`?querytest_options`](https://joekirincic.github.io/querytest-r/reference/querytest_options.md)
  says Python querytest has the same four settings.
