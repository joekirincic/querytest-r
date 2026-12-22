# Rewrite a query so its mocked tables become CTEs

Replaces every real-table reference in `sql` that matches a key in
`mocks` with an injected CTE built from that mock's rows, and returns
the rewritten statement. The result is self-contained: no temp tables,
no schema setup, no database state to clean up. Tables you leave
unmocked are *passthrough* tables: they are left alone and resolve
against whatever connection eventually runs the SQL.

## Usage

``` r
render_mocked(
  sql,
  mocks,
  source_dialect = getOption("querytest.source_dialect"),
  ...,
  strict = getOption("querytest.strict", TRUE),
  select_cte = NULL,
  pretty = FALSE
)
```

## Arguments

- sql:

  The query under test, as a character vector. A vector longer than one
  is joined with newlines, so `readLines("query.sql")` works.

- mocks:

  A named list of data frames, one per table to mock, each holding that
  table's mock rows (tibbles and data.tables work too), or a
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
  where columns need types their values cannot give. Each name is
  matched to the query's tables after the dialect's identifier
  normalization, so in Postgres the name `"orders"` matches an unquoted
  `Orders` or `orders` in `sql`. A schema-qualified table needs its
  qualified name (`"analytics.orders"`), and a quoted identifier needs
  its quotes in the name (`'"Orders"'` for `FROM "Orders"`). A name that
  matches nothing suggests the one that would have.

- source_dialect:

  The dialect `sql` is written in: a dialect name such as `"postgres"`,
  `"bigquery"` or `"snowflake"`, optionally followed by settings.
  [dialects](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md)
  lists the names and settings. Defaults to the
  `querytest.source_dialect` option; with neither, it is an error (see
  [querytest_options](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md)).

- ...:

  Must be empty. The arguments after `source_dialect` must be named, as
  they are keyword-only in Python querytest, so a call that passes them
  by position fails with a `querytest_invalid_argument_error` instead of
  shifting a value into the wrong argument. So does the removed
  `schemas` argument, whose message says how to write it with
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md).

- strict:

  If `TRUE`, signal a `querytest_unmocked_table_error` when a mock key
  matched no table in the query (usually a typo). **`TRUE` by default**,
  as in Python querytest; the `querytest.strict` option changes the
  default. Pass `FALSE` when one shared fixture list is meant to cover
  several queries.

- select_cte:

  The name of a top-level CTE whose rows to return instead of the
  query's final `SELECT`.

- pretty:

  If `TRUE`, format the rewritten SQL one clause per line, with each
  mock row on lines of its own, so a snapshot of it diffs readably. The
  query is the same either way.

## Value

A single string: the rewritten query, in `source_dialect`.

## Details

The rewritten query is in `source_dialect`: `render_mocked()` rewrites,
it does not translate. To rewrite *and* execute in one step, see
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md),
which renders for the database it runs on. To see what the rewrite
matched without rendering it, see
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md).
To render the rewritten query in another dialect, use
[`to_sql()`](https://joekirincic.github.io/querytest-r/dev/reference/to_sql.md)
on a plan from
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md):
`to_sql(analyze(sql, mocks, "postgres"), "duckdb")`.

## Mocks and types

One rule: **a column's SQL type comes from its values.** Where there are
no values to read it from (a zero-row mock, or a column that is entirely
`NA`), or where a bare literal would not carry it (doubles, dates,
date-times, 64-bit integers), the type comes from the column's R class
instead. A type given with
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
always wins over both.

Columns with values become bare literals:

- integer becomes an integer literal. In R, `1` is a double, which is a
  `DOUBLE` (below): write `1L` (or `1:3`) for an integer column, or pin
  the type with
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md).

- character and factor (its labels) become strings; logical becomes
  `TRUE`/`FALSE`; `NA` of every type becomes `NULL`.

Columns typed from their class:

|                                            |             |
|--------------------------------------------|-------------|
| R class                                    | SQL type    |
| `Date`                                     | `DATE`      |
| `POSIXct`, `POSIXlt`                       | `TIMESTAMP` |
| `integer64` (bit64)                        | `BIGINT`    |
| double                                     | `DOUBLE`    |
| integer, zero rows or all `NA`             | `INT`       |
| character or factor, zero rows or all `NA` | `VARCHAR`   |
| logical, zero rows                         | `BOOLEAN`   |

So an empty mock needs no types: `orders[0, ]` will do. A double is a
`DOUBLE` with or without values, as a Python `float` is in querytest-py:
a bare decimal literal such as `0.1` would be a `DECIMAL` in DuckDB, so
arithmetic on it would be decimal arithmetic.

The one column that must be given a type is an **entirely `NA` logical
column** (a bare `NA`), because its class is usually not what you meant.
Type the `NA` instead (`NA_integer_`, `NA_character_`, `as.Date(NA)`,
...) or give the column's type with
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md).

[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
is also for a type that no R class has, such as an exact
`DECIMAL(12, 2)` or a `TIMESTAMPTZ`. Wrap only the mocks that need it:

    mocks = list(
      customers = customers,
      orders = mock_table(orders, types = list(amount = "DECIMAL(12, 2)"))
    )

`NaN`, `Inf` and `-Inf` round-trip, with or without a type given, except
that SQLite cannot store `NaN` (a `querytest_ambiguous_type_error` when
rendering for SQLite). Any other column class (list-columns, `difftime`,
`hms`, ...) is rejected: convert it first.

## 64-bit integers

An `integer64` column (from the bit64 package) is sent exactly and typed
`BIGINT`, so ids beyond `2^53` survive. A double column is not treated
specially, however large its whole numbers: `3000000000` is a `DOUBLE`,
so `CAST(id AS VARCHAR)` gives `"3000000000.0"`. Use
[`bit64::as.integer64()`](https://bit64.r-lib.org/reference/as.integer64.character.html)
or a `BIGINT` type in
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
for ids.

Results come back as the DBI driver returns them. The default DuckDB
connection of
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
returns `BIGINT` values (including `COUNT(*)`) as doubles, which are
exact only up to `2^53`; see that function for an exact connection.

## Timestamps and time zones

A `POSIXct` is an instant, and **SQL sees it on the UTC clock**: it is
written as UTC with a `+00:00` offset, to microsecond precision,
whatever its `tzone` attribute and whatever the machine's time zone. So
the rendered SQL is the same on every machine, and values come back from
DuckDB as the same instant you put in.

A `TIMESTAMP` column (the inferred type) holds that UTC wall clock: a
New York `2024-01-31 23:30` is `2024-02-01 04:30` in SQL, and falls in
February for `DATE_TRUNC('month', ...)`. When the wall clock matters,
build the timestamps in UTC:
`as.POSIXct("2024-01-31 23:30", tz = "UTC")`.

querytest-py types the same instant, an aware Python `datetime`, as a
`TIMESTAMPTZ` instead. DuckDB's R driver returns a `TIMESTAMP` as a
`POSIXct` labelled UTC, the instant you put in, while its Python driver
returns one without a time zone; each package picks the type that
round-trips (see
`docs/adr/0004-datetime-mock-types-differ-from-python.md` in the source
repository). A type given with
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
wins in either.

`TIMESTAMP` is read in the source dialect. In BigQuery, Databricks,
Spark, MySQL and StarRocks it names an instant, so there a `POSIXct`
column is a `TIMESTAMPTZ` on DuckDB. For a plain `TIMESTAMP`, give the
column `querytest_type("TIMESTAMP")` with
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md).

A date-time with **no time zone** is the trap.
`as.POSIXct("2024-01-31 21:00:00")`, with no `tz`, is read in the
machine's time zone, so the same fixture is a different instant on a
machine in another zone, and a test can pass on a laptop and fail in CI.
querytest cannot fix that, since the instant is decided before it sees
the value, so it signals a `querytest_timezone_warning` naming every
such column as `table.column`, once per call. Give the column a zone
where you build it (`tz = "UTC"`). If the values are already the
instants you mean, as from
[`Sys.time()`](https://rdrr.io/r/base/Sys.time.html), label them with
`attr(x, "tzone") <- "UTC"`. To silence the warning instead, wrap the
call in `suppressWarnings(..., classes = "querytest_timezone_warning")`.
A `POSIXlt` made without `tz` while the `TZ` environment variable is set
records that zone's name, so querytest cannot tell it was given none.

For a `TIMESTAMPTZ` column, give its type with
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md).
DuckDB's time-zone-aware functions on `TIMESTAMPTZ` (such as
`DATE_TRUNC`) need its ICU extension, which DuckDB downloads on first
use; on a machine without network access they fail with an "Extension
Autoloading Error". Once ICU is loaded, those functions bucket in the
session time zone.

**The default connection of
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
runs in UTC**, whatever the machine's time zone, as in Python querytest,
so such a query gives the same rows on every machine. R's duckdb does
not bundle ICU, so querytest never loads it just to set the zone: when
ICU is installed it is loaded and the zone set to UTC before the query
runs; when the query itself makes DuckDB download and load ICU, the
query is run again in UTC (once: from then on ICU is installed). A query
that needs no ICU never loads it.

Your own `connection` keeps whatever zone you give it, and so does a
connection from a `querytest.connection` factory (see
[querytest_options](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md)).
To run in another zone, pass a DuckDB connection on which you have run
`SET TimeZone`; the query is translated for it just the same. That
statement loads ICU, downloading it if it is not installed, so in a
factory it runs for every call, and on a machine that cannot download
ICU every query fails, even one that never touches a time zone.

## Dialects

`source_dialect` is a dialect name such as `"postgres"`, `"bigquery"` or
`"snowflake"`, optionally followed by settings: see
[dialects](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md)
for the names and settings. An unknown name is a
`querytest_invalid_argument_error` that suggests the nearest names.

## Errors

Every error is an R condition inheriting from `querytest_error`,
whichever side of the bridge it came from. See
[querytest_error](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md)
for the classes.

## See also

Other querytest API:
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md),
[`dialects`](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md),
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md),
[`querytest_error`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md),
[`querytest_options`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md),
[`querytest_warning`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_warning.md),
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)

## Examples

``` r
sql <- "SELECT user_id, COUNT(*) AS n FROM events GROUP BY user_id"
cat(render_mocked(
  sql,
  mocks = list(events = data.frame(user_id = c(1L, 1L, 2L))),
  source_dialect = "duckdb"
))
#> WITH __qt_mock__events AS (SELECT 1 AS user_id UNION ALL SELECT 1 AS user_id UNION ALL SELECT 2 AS user_id) SELECT user_id, COUNT(*) AS n FROM __qt_mock__events AS events GROUP BY user_id
```
