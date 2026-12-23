# Expect a query to return the given rows

Runs `sql` against `mocks` with
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
and compares the rows with `expected`. A testthat expectation: use it
inside
[`test_that()`](https://testthat.r-lib.org/reference/test_that.html).

## Usage

``` r
expect_query_result(
  sql,
  mocks,
  expected,
  source_dialect = getOption("querytest.source_dialect"),
  ...,
  strict = getOption("querytest.strict", TRUE),
  ignore_row_order = FALSE,
  ignore_col_order = FALSE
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

- expected:

  A data frame (or tibble) of the rows you expect.

- source_dialect:

  The dialect `sql` is written in: a dialect name such as `"postgres"`,
  `"bigquery"` or `"snowflake"`, optionally followed by settings.
  [dialects](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md)
  lists the names and settings. Defaults to the
  `querytest.source_dialect` option; with neither, it is an error (see
  [querytest_options](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md)).

- ...:

  Other arguments to
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md),
  by name: `strict_translation`, `select_cte`, `connection`, `params`,
  `pretty`. The dialect the query runs in follows from `connection`, as
  in
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md).

- strict:

  As in
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md):
  `TRUE` by default (or the `querytest.strict` option), so a mock key
  that matches nothing is an error rather than a test of the wrong
  table.

- ignore_row_order:

  If `TRUE`, compare the rows in any order.

- ignore_col_order:

  If `TRUE`, compare the columns in any order, matching them by name.
  Both sides must still have the same column names.

## Value

The result rows, invisibly, so expectations can be chained.

## Comparison

The comparison is about rows, not containers:

- Tibbles, data.tables and data frames compare alike; row names are
  ignored.

- Integer and double compare by value, so `COUNT(*)`, which DuckDB
  returns as a double, equals `2L`. Doubles compare with testthat's
  usual tolerance.

- Date-times compare as instants: a different time zone attribute alone
  is not a difference. A `TIMESTAMP` comes back from DuckDB labelled
  UTC. Give the date-times in `expected` a time zone, as in
  `as.POSIXct("2024-01-31 23:30", tz = "UTC")`. Without `tz` they are
  read in the machine's zone, so the same test can pass on one machine
  and fail on another.

- Column names must match, and every other type difference (Date against
  character, factor against character) counts.

- Column order counts too, because a query fixes it with its `SELECT`
  list. Pass `ignore_col_order = TRUE` to match columns by name instead,
  for an `expected` built in another order, as `dplyr::summarise()` or
  [`tibble::tribble()`](https://tibble.tidyverse.org/reference/tribble.html)
  may build it. If the columns match apart from their order, the failure
  says so.

- Row order counts, because SQL only promises an order the query asks
  for with `ORDER BY`. Pass `ignore_row_order = TRUE` to compare the
  rows as a set. If the rows match apart from their order, the failure
  says so.

On failure it prints the differences, then the rewritten SQL that ran,
pretty-printed, with each mock as one line, and cut to its first 30
lines.

## The SQL in a failure

The SQL is your query as querytest rewrote and ran it, in the dialect it
ran in (DuckDB's for `connection = NULL`), which may read differently
from the dialect you wrote it in. With `select_cte`, it ends with
`SELECT * FROM` that CTE.

Each mock is one line, `<name> AS (<N mock rows>)`: the CTE that stands
in for the table (`__qt_mock__shop__orders` for `shop.orders`) and the
number of rows you gave it. The rows themselves are left out, so the 30
lines go to your query, and the SQL does not run as shown. The last line
names the call that gives the whole statement, mock rows included: fill
in `...` from the test. It is
`to_sql(analyze(...), "duckdb", pretty = TRUE)` for a query that was
translated (with `select_cte` too, if you passed it), and
`render_mocked(..., pretty = TRUE)` for one that ran as written.

If the query reads no mock, or querytest cannot shorten the mocks this
way, the SQL is shown as it ran, and there is a last line only when
lines were cut.

## Snapshots

There is no snapshot expectation. To snapshot the SQL that ran, use
`testthat::expect_snapshot(cat(to_sql(analyze(...), "duckdb", pretty = TRUE)))`.
`pretty = TRUE` puts each clause and each mock row on lines of its own,
so the snapshot diffs readably.
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
gives the SQL in the source dialect instead, which is what runs only on
your own `connection`.

## Examples

``` r
testthat::test_that("revenue is summed by status", {
  expect_query_result(
    "SELECT status, SUM(amount) AS total FROM orders GROUP BY status",
    list(orders = data.frame(
      status = c("paid", "paid", "refunded"),
      amount = c(10L, 15L, 7L)
    )),
    data.frame(status = c("paid", "refunded"), total = c(25, 7)),
    source_dialect = "postgres",
    ignore_row_order = TRUE
  )
})
#> Test passed with 1 success 🥇.
```
