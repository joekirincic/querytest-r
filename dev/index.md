# querytest

Unit-test SQL queries in R by replacing real table references with CTEs
built from mock data frames. The rewritten query is self-contained, so
it runs on any DBI connection, or can be handed off to your own engine
as a string.

querytest brings the Python package
[querytest](https://github.com/joekirincic/querytest-py) to R through
[reticulate](https://rstudio.github.io/reticulate/). Python does the
rewrite; the query always runs in R.

> **Status: experimental.** The API mirrors Python querytest and is
> tested on every change, but may still change before version 1.0.
> Changes that affect your code are listed in NEWS, and an argument that
> was renamed or removed fails with an error that says what to write
> instead.

## Install

``` r

# install.packages("pak")
pak::pak("joekirincic/querytest-r@*release")
```

That installs the latest release. For the development version, use
`pak::pak("joekirincic/querytest-r")`.

The first time you use querytest, reticulate downloads the Python
package, and Python 3.12 or later if you don’t have it. If you manage
Python yourself, see
[`?querytest_available`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_available.md).
[`querytest_sitrep()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_sitrep.md)
says which Python querytest uses, why, and the versions of querytest and
sqlglot in it. The R package needs Python querytest 0.4.0 or later.

## Quick start

``` r

library(querytest)

run_mocked(
  "SELECT user_id, COUNT(*) AS n FROM analytics.events
   GROUP BY user_id ORDER BY user_id",
  mocks = list("analytics.events" = data.frame(user_id = c(1L, 1L, 2L))),
  source_dialect = "postgres"
)
#>   user_id n
#> 1       1 2
#> 2       2 1
```

By default,
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
runs the rewritten query on a fresh in-memory DuckDB database,
translating it to DuckDB’s dialect on the way. Pass `connection =` to
run it on your own DBI connection instead, so dialect-specific functions
and types behave as they would in production.

Column types come from your data: integers, doubles, strings, logicals,
dates and date-times all work without declaring anything, and so do
empty mocks such as `orders[0, ]`. Where a column needs a type its
values cannot give, such as an exact `DECIMAL(12, 2)`, a `TIMESTAMPTZ`
or a column of bare `NA`, wrap that one mock in
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md):

``` r

mocks = list(
  customers = customers,
  orders = mock_table(orders, types = list(amount = "DECIMAL(12, 2)"))
)
```

## In a test

[`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md)
is a testthat expectation that runs the query and compares the rows:

``` r

testthat::test_that("events are counted per user", {
  expect_query_result(
    "SELECT user_id, COUNT(*) AS n FROM events GROUP BY user_id ORDER BY user_id",
    list(events = data.frame(user_id = c(1L, 1L, 2L))),
    data.frame(user_id = 1:2, n = c(2L, 1L)),
    source_dialect = "postgres"
  )
})
#> Test passed with 1 success 🥳.
```

Set `options(querytest.source_dialect = "postgres")` in your test setup
and the dialect can be left out of every call.

## Just the rewritten SQL

[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
returns the rewritten query as a string, to run however you like.
`pretty = TRUE` lays it out one clause per line:

``` r

sql <- render_mocked(
  "SELECT * FROM analytics.events",
  mocks = list("analytics.events" = data.frame(user_id = 1L)),
  source_dialect = "postgres",
  pretty = TRUE
)
cat(sql)
#> WITH __qt_mock__analytics__events AS (
#>   SELECT
#>     1 AS user_id
#> )
#> SELECT
#>   *
#> FROM __qt_mock__analytics__events AS events
```

[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
is exactly this followed by
[`DBI::dbGetQuery()`](https://dbi.r-dbi.org/reference/dbGetQuery.html).

## Inspect what happened

[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
describes the rewrite *without* running it: which tables were
**mocked**, which were left as **passthrough** (resolved against your
real connection), and which mock keys went **unused**, meaning a mock
that matched nothing, usually a typo.

``` r

analyze(
  "SELECT * FROM analytics.events e JOIN dim_date d ON e.d = d.d",
  mocks = list(
    "analytics.events" = data.frame(d = 1L),
    "analytics.event" = data.frame(d = 1L)
  ),
  source_dialect = "duckdb"
)
#> <querytest_plan> source dialect: duckdb
#> ! unused mocks: analytics.event
#>   These mock keys matched no table in the query. Usually a typo.
#>   mocked:       analytics.events
#>   passthrough:  dim_date
#>   CTEs:         (none)
```

[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
and
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
make an unused mock an error, a `querytest_unmocked_table_error`, so a
typo cannot silently test the real table. Pass `strict = FALSE` when one
shared list of mocks is meant to cover several queries. Passthrough
tables are always allowed: leaving real tables to resolve against your
connection is a supported workflow, not an error.

## How it works

querytest parses your SQL with [sqlglot](https://sqlglot.com), finds
every real-table reference (CTEs already in the query are left alone),
and rewrites the query so each mocked table is replaced by an injected
CTE built from the mock rows. The output is a single self-contained
statement.

In R, only your mock data and the SQL string cross into Python. The
query runs in R, over DBI, and its results never pass through Python.

## Dialect translation

[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
renders the query for the database it runs on, so you can write
Postgres- or Redshift-flavoured SQL, say, and run it on DuckDB. The
connection decides: with no `connection`, or a DuckDB one, the query is
translated to DuckDB; with a SQLite one, to SQLite; any other connection
gets the query in its `source_dialect`, untranslated. Where a construct
may not keep its meaning, such as an integer division whose operands
cannot be proven integer, querytest leaves it as is and warns, once per
call, listing every such **translation gap**. Pass
`strict_translation = TRUE` to make that an error, or ask
`translation_gaps(analyze(...), "duckdb")` for the list.

[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
returns the rewritten query in its `source_dialect`. To see it in
another dialect, such as the DuckDB SQL that
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
runs, use `to_sql(analyze(sql, mocks, "postgres"), "duckdb")`.

## Learn more

- [`vignette("querytest")`](https://joekirincic.github.io/querytest-r/dev/articles/querytest.md):
  getting started, including types, table names, timestamps, passthrough
  tables, dialects and current limits.
- [`vignette("testing-sql")`](https://joekirincic.github.io/querytest-r/dev/articles/testing-sql.md):
  unit-testing SQL with testthat.
- [`?mock_table`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md):
  giving a mock’s columns their SQL types.
- [`?querytest_options`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md):
  project-wide defaults.
- [`?querytest_error`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md):
  every error class, for
  [`tryCatch()`](https://rdrr.io/r/base/conditions.html) and
  `expect_error()`.
