# Testing SQL with testthat

querytest lets you unit-test SQL the way you unit-test R code: write a
few rows for each table a query reads (its **mocks**), and the rows the
query should return. This vignette sets up such tests for a project. If
you have not used querytest before,
[`vignette("querytest")`](https://joekirincic.github.io/querytest-r/dev/articles/querytest.md)
is a shorter way in, but you don’t need it to follow this one.

``` r

library(querytest)
library(testthat)
```

## Without a package

If you work in scripts or R Markdown, one file is enough. Save this as
`test-orders.R`, next to your query:

``` r

library(querytest)
library(testthat)

test_that("a customer with no orders counts zero", {
  expect_query_result(
    readLines("orders_per_customer.sql"),
    mocks = list(
      shop.customers = data.frame(id = 1:2, name = c("Ann", "Bo")),
      shop.orders = data.frame(id = 10L, customer_id = 1L)
    ),
    expected = data.frame(name = c("Ann", "Bo"), orders = c(1L, 0L)),
    source_dialect = "postgres"
  )
})
```

Run it from that folder, in a terminal:

    Rscript test-orders.R

A failing test prints the rows that differ, and stops the script with an
error. In an R Markdown report, the same
[`test_that()`](https://testthat.r-lib.org/reference/test_that.html)
block in a chunk stops the report from knitting.

If your queries belong to an R package, or several tests share mocks and
settings, use the layout below.

## The layout

In an R package, the tests need these files:

    DESCRIPTION               Suggests: querytest, testthat (>= 3.0.0)
                              Remotes: joekirincic/querytest-r@*release
    inst/sql/
      customer_revenue.sql    a query your package runs
    tests/
      testthat.R              made by usethis::use_testthat()
      testthat/
        helper-querytest.R    library(querytest), and the helpers below
        setup.R               options(querytest.source_dialect = "postgres")
        test-customer_revenue.R

Put [`library(querytest)`](https://joekirincic.github.io/querytest-r/)
in a helper file. Without it, the tests can pass on your machine and
fail in `R CMD check`, which can’t find
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md).
testthat runs helper files before `setup.R`. So a
[`reticulate::py_require()`](https://rstudio.github.io/reticulate/reference/py_require.html)
that pins a Python package belongs at the top of the helper, before
anything uses querytest.

`Remotes` tells pak and the r-lib GitHub Actions where to find
querytest, which is not on CRAN.

## Set the project’s defaults once

Most projects test queries written in one dialect. Say so once, in
`tests/testthat/setup.R`, and every call in the suite can leave it out:

``` r

options(querytest.source_dialect = "postgres")
```

The dialect is the kind of SQL your queries are written in;
[`?dialects`](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md)
lists the names. By default queries run on a new in-memory DuckDB
database, and querytest translates them to DuckDB first.

The other options are `querytest.strict`, `querytest.strict_translation`
and `querytest.connection`, which configures that in-memory database,
for example to return 64-bit integers exactly:

``` r

options(querytest.connection = function() {
  DBI::dbConnect(duckdb::duckdb(bigint = "integer64"))
})
```

[`?querytest_options`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md)
describes them all. An argument you pass always wins over its option.

## Keep the SQL in files

A query under test should be the same text your pipeline runs, not a
copy pasted into a test. Keep it in a `.sql` file and read it in. `sql`
accepts a character vector and joins it with newlines, so
[`readLines()`](https://rdrr.io/r/base/readLines.html) output works
directly:

``` r

sql <- readLines(file.path(sql_dir, "customer_revenue.sql"))
cat(sql, sep = "\n")
#> WITH paid AS (
#>   SELECT customer_id, amount
#>   FROM orders
#>   WHERE status = 'paid'
#> ),
#> per_customer AS (
#>   SELECT customer_id, SUM(amount) AS revenue, COUNT(*) AS n_orders
#>   FROM paid
#>   GROUP BY customer_id
#> )
#> SELECT customer_id, revenue, revenue / n_orders AS avg_order
#> FROM per_customer
#> ORDER BY customer_id
```

A common layout is `inst/sql/` for the queries themselves, read with
`system.file("sql", "customer_revenue.sql", package = "yourpkg")`, and
one test file per query under `tests/testthat/`.

## Build fixtures with a helper

Most tests of one query want nearly the same mock rows, varied in one
way. A small function in `tests/testthat/helper-fixtures.R` gives each
test a sensible default it can override:

``` r

mock_orders <- function(...) {
  defaults <- data.frame(
    customer_id = c(1L, 1L, 2L, 3L),
    amount = c(10L, 20L, 5L, 99L),
    status = c("paid", "paid", "paid", "refunded")
  )
  overrides <- list(...)
  defaults[names(overrides)] <- overrides
  defaults
}
```

Use integers (`10L`) for integer columns. R’s `10` is a double, and a
double column is a different SQL type, which changes the meaning of
integer division. Where a column needs a type R has no class for, wrap
the fixture:
`mock_table(mock_orders(), types = list(amount = "DECIMAL(12, 2)"))`.
See “Pinning a type” in
[`vignette("querytest")`](https://joekirincic.github.io/querytest-r/dev/articles/querytest.md).

## Test the result rows

[`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md)
runs the query against the mocks and compares the rows it returns with
the rows you expect. Make them exactly the rows you can work out by
hand:

``` r

test_that("revenue is summed per customer over paid orders only", {
  expect_query_result(
    sql,
    list(orders = mock_orders()),
    data.frame(customer_id = c(1L, 2L), revenue = c(30, 5), avg_order = c(15, 5))
  )
})
#> Test passed with 1 success 🥳.
```

It compares rows, not containers. These differences are ignored:

- a tibble or data.table against a data frame, and row names;
- integer against double, so `revenue = c(30, 5)` matches whatever
  numeric type the database returns for a `SUM()`;
- the time zone attribute of a date-time: date-times compare as
  instants. Give expected date-times a zone, as in
  `as.POSIXct("2024-01-31 23:30", tz = "UTC")`. Without `tz` they are
  read in the machine’s zone, and the test can fail on another machine.

These still count: column names, every other type difference (a `Date`
against a string, say), **column order** and **row order**. SQL only
promises an order the query asks for with `ORDER BY`, so a query without
one should be tested with `ignore_row_order = TRUE`. The `SELECT` list
does fix the column order, but if you build `expected` in another order
(with `dplyr::summarise()`, say), pass `ignore_col_order = TRUE` to
match columns by name. If the rows or the columns match apart from their
order, the failure says so.

On failure you see the differences and the rewritten SQL that ran:

``` r

test_that("a wrong expectation shows what the query returned", {
  expect_query_result(
    sql,
    list(orders = mock_orders()),
    data.frame(customer_id = c(1L, 2L), revenue = c(30, 6), avg_order = c(15, 6))
  )
})
#> ── Failure: a wrong expectation shows what the query returned ──────────────────
#> The query's rows differ from `expected`.
#> 
#> actual vs expected
#>                 revenue avg_order
#>   actual[1, ]        30        15
#> - actual[2, ]         5         5
#> + expected[2, ]       6         6
#> 
#>   `actual$revenue`: 30.0 5.0
#> `expected$revenue`: 30.0 6.0
#> 
#>   `actual$avg_order`: 15.0 5.0
#> `expected$avg_order`: 15.0 6.0
#> 
#> The rewritten SQL that ran, with the mock rows left out:
#> WITH __qt_mock__orders AS (<4 mock rows>),
#> paid AS (
#>   SELECT
#>     customer_id,
#>     amount
#>   FROM __qt_mock__orders AS orders
#>   WHERE
#>     status = 'paid'
#> ), per_customer AS (
#>   SELECT
#>     customer_id,
#>     SUM(amount) AS revenue,
#>     COUNT(*) AS n_orders
#>   FROM paid
#>   GROUP BY
#>     customer_id
#> )
#> SELECT
#>   customer_id,
#>   revenue,
#>   revenue // CASE WHEN n_orders = 0 THEN ERROR('division by zero') ELSE n_orders END AS avg_order
#> FROM per_customer
#> ORDER BY
#>   customer_id
#> For the full SQL, see `to_sql(analyze(...), "duckdb", pretty = TRUE)`.
#> Error:
#> ! Test failed with 1 failure and 0 successes.
```

That SQL is your query as querytest rewrote and ran it:

- Each mock is one line, `<name> AS (<N mock rows>)`: the CTE that
  stands in for the table (`__qt_mock__orders` for `orders`) and the
  number of rows you gave it. The rows are left out, so this SQL does
  not run as shown.
- The rest is your query in the dialect it ran in. Here that is DuckDB,
  so Postgres’s integer division is written `//`. With `select_cte`, it
  ends with `SELECT * FROM` that CTE.
- At most 30 lines are shown.

The last line names the call that gives the whole statement, mock rows
included. Fill in `...` from the test: the query, the mocks, and any
other arguments that function takes. When the query ran untranslated, as
on your own Postgres connection, the call is
`render_mocked(..., pretty = TRUE)`.

The tests here pass no `strict`: it is on by default, so a misspelled
mock name fails the test instead of quietly testing the wrong table.

## Test the edge cases SQL gets wrong

The cases worth a test are the ones SQL handles in surprising ways.
Here, `revenue / n_orders` is written for Postgres, where dividing two
integers truncates. querytest preserves that when it translates to
DuckDB, because your mock rows prove both columns are integers:

``` r

test_that("average order value uses integer division, as in Postgres", {
  orders <- mock_orders(
    customer_id = c(1L, 1L, 1L, 2L),
    amount = c(10L, 10L, 11L, 5L),
    status = "paid"
  )
  expect_query_result(
    sql,
    list(orders = orders),
    data.frame(customer_id = c(1L, 2L), revenue = c(31, 5), avg_order = c(10, 5))
  )
})
#> Test passed with 1 success 🥇.
```

`NULL` handling is another. An `NA` in a mock becomes `NULL`:

``` r

test_that("orders with a missing amount do not poison the total", {
  orders <- mock_orders(amount = c(10L, NA, 5L, 99L))
  out <- run_mocked(sql, list(orders = orders))

  expect_equal(out$revenue[out$customer_id == 1L], 10)
})
#> Test passed with 1 success 🥇.
```

When a test is about one value rather than the whole result,
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
and an ordinary expectation are often clearer, as here.

An empty table is a third. It needs nothing special: the columns’ types
come from their R classes.

``` r

test_that("no orders means no rows, not an error", {
  expect_query_result(
    sql,
    list(orders = mock_orders()[0, ]),
    data.frame(customer_id = integer(), revenue = numeric(), avg_order = numeric())
  )
})
#> Test passed with 1 success 🌈.
```

## Test one CTE at a time

When a test fails on a long query, the failure is somewhere in a chain
of CTEs. `select_cte` returns the rows of one step, so each step can
have its own test. Arguments of
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
such as `select_cte` and `connection` pass straight through
[`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md):

``` r

test_that("the paid step drops refunded orders", {
  expect_query_result(
    sql,
    list(orders = mock_orders()),
    data.frame(customer_id = c(1L, 1L, 2L), amount = c(10L, 20L, 5L)),
    select_cte = "paid",
    ignore_row_order = TRUE
  )
})
#> Test passed with 1 success 🎊.
```

## Test that errors are the right errors

Every querytest error has its own class, so a test can assert the exact
failure rather than matching message text:

``` r

test_that("a misspelled mock is caught", {
  expect_error(
    run_mocked(sql, list(ordrs = mock_orders())),
    class = "querytest_unmocked_table_error"
  )
})
#> Test passed with 1 success 😀.
```

`querytest_unmocked_table_error` means a mock you passed matched no
table; `querytest_passthrough_error` means a table the query reads has
no mock.
[`?querytest_error`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md)
lists every class.

## Decide what to do about a translation gap

A **translation gap** is a part of the query that may not keep its
meaning on DuckDB. The test still runs, with a warning that names the
part. Here it is a Postgres `NUMERIC` divided by 100, to turn cents into
an amount:

``` r

in_euros <- "SELECT SUM(cents)::numeric(12, 2) / 100 AS total FROM payments"
payments <- data.frame(cents = c(1050L, 250L))

run_mocked(in_euros, list(payments = payments))
#> Warning in run_mocked(in_euros, list(payments = payments)): run_mocked() runs
#> this query on an in-memory DuckDB database (no `connection`), so it translated
#> it from postgres to duckdb, and these constructs may not keep their postgres
#> meaning: division CAST(SUM(cents) AS DECIMAL(12, 2)) / 100: a NUMERIC divided
#> in postgres stays NUMERIC, while duckdb divides a DECIMAL as a DOUBLE, so the
#> digits after the 15th or 16th differ. Pass `strict_translation = TRUE` to raise
#> instead, or `connection =` to a postgres database to run it untranslated.
#>   total
#> 1    13
```

You have three choices:

- **Remove the gap.** If the warning says that a type is unknown, or
  that a division is “not provably faithful”, querytest can’t see the
  type of a column. Mock its table, or give the column a type with
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md).

- **Accept it**, once you have checked that the difference can’t matter
  for your data. DuckDB’s answer here is right to about 15 digits, which
  is enough for any amount under a trillion, to the cent. Accept the gap
  in that one test, and say why:

  ``` r

  test_that("payments are totalled in euros", {
    # A NUMERIC division: DuckDB's DOUBLE is exact enough for these amounts.
    suppressWarnings(
      expect_query_result(
        in_euros,
        list(payments = payments),
        data.frame(total = 13),
        strict_translation = FALSE
      ),
      classes = "querytest_translation_gap_warning"
    )
  })
  #> Test passed with 1 success 🥇.
  ```

- **Avoid it.** Run the test on your own database: see [Testing against
  a real database](#testing-against-a-real-database).

A warning is easy to miss in a long test run.
`options(querytest.strict_translation = TRUE)` in `setup.R` makes every
gap an error, except in the tests that accept one as above.

## Snapshot the rewritten SQL

To notice when the SQL that runs changes, snapshot it. `pretty = TRUE`
puts each clause and each mock row on lines of its own, so a changed
value shows up as a one-line diff:

``` r

test_that("the SQL that runs is stable", {
  plan <- analyze(sql, list(orders = mock_orders()))
  expect_snapshot(cat(to_sql(plan, "duckdb", pretty = TRUE)))
})
```

Snapshots of SQL text change whenever sqlglot’s formatting does, so keep
them for the queries where the text matters, and test rows everywhere
else.

## Skip when Python is not there

Your tests need querytest’s Python side, which a machine with no
internet connection or a CRAN check will not have. Skip rather than fail
there, with a helper in `tests/testthat/helper-querytest.R`:

``` r

skip_if_no_querytest <- function() {
  skip_if_not(querytest_available(), "querytest's Python side is not available")
}
```

and call `skip_if_no_querytest()` at the top of each test that runs a
query.

A skip has a cost: if the environment breaks, every test skips and the
suite still passes. Where you *expect* Python, in your own CI, make a
skip a failure instead. querytest’s own suite does this with an
environment variable:

``` r

skip_if_no_querytest <- function() {
  if (querytest_available()) {
    return(invisible(TRUE))
  }
  if (identical(Sys.getenv("REQUIRE_QUERYTEST"), "true")) {
    fail("REQUIRE_QUERYTEST is set but querytest's Python side is unavailable")
  }
  skip("querytest's Python side is not available")
}
```

Set `REQUIRE_QUERYTEST=true` in your CI jobs, which need no extra step
to install Python. If they run `R CMD check`, they also need
`NOT_CRAN=true`, because
[`querytest_available()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_available.md)
is `FALSE` in a CRAN check; the r-lib GitHub Actions set it for you.

## Run the tests in CI

In GitHub Actions, the r-lib actions are all a package needs: the first
test that runs a query sets up Python, on Linux, macOS and Windows
alike, and `check-r-package` sets `NOT_CRAN=true`. Set
`REQUIRE_QUERYTEST` so a broken set-up fails the job rather than
skipping every test.

`RETICULATE_PYTHON: managed` makes reticulate set up its own Python even
if the runner, or a virtual environment in the working directory, has
another. `RETICULATE_UV: managed` does the same for uv, the tool that
downloads Python. It keeps every download in one directory, which the
job caches:

``` yaml
on: [push, pull_request]

jobs:
  check:
    runs-on: ${{ matrix.os }}
    strategy:
      fail-fast: false
      matrix:
        os: [ubuntu-latest, macos-latest, windows-latest]
    env:
      REQUIRE_QUERYTEST: "true"
      RETICULATE_PYTHON: managed
      RETICULATE_UV: managed
    steps:
      - uses: actions/checkout@v5
      - uses: r-lib/actions/setup-r@v2
        with:
          use-public-rspm: true
      - uses: r-lib/actions/setup-r-dependencies@v2
        with:
          extra-packages: any::rcmdcheck
          needs: check
      - name: Find reticulate's cache
        shell: Rscript {0}
        run: |
          cat("RETICULATE_CACHE=", tools::R_user_dir("reticulate", "cache"), "\n",
              sep = "", file = Sys.getenv("GITHUB_ENV"), append = TRUE)
      - uses: actions/cache@v4
        with:
          path: ${{ env.RETICULATE_CACHE }}
          key: reticulate-${{ runner.os }}
      - uses: r-lib/actions/check-r-package@v2
```

`use-public-rspm: true` matters here: it installs duckdb as a binary.
Compiling duckdb from source can take over half an hour.

The job needs the network the first time: see “Offline and locked-down
machines” in
[`?querytest_available`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_available.md)
for the hosts. To hold sqlglot, which does querytest’s parsing and
translation, at one version across runs, see “Versions” there.

## Testing against a real database

Mocking every table makes a test fast and independent of any database,
but sometimes the point is to run on the real engine: its functions, its
types, its quirks. Pass a DBI connection as `connection`, and any table
you do not mock is read from it (a **passthrough table**). In a test,
open the connection and close it in the same block:

``` r

test_that("joins against the real customer table", {
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbWriteTable(con, "customers", data.frame(customer_id = 1:2, name = c("Ann", "Bo")))

  expect_query_result(
    "SELECT c.name, SUM(o.amount) AS total
     FROM orders o JOIN customers c USING (customer_id)
     WHERE o.status = 'paid'
     GROUP BY c.name ORDER BY c.name",
    list(orders = mock_orders()),
    data.frame(name = c("Ann", "Bo"), total = c(30, 5)),
    source_dialect = "duckdb",
    connection = con
  )
})
#> Test passed with 1 success 🥳.
```

Here the database is a throwaway DuckDB database in memory; in your own
tests it might be a Postgres container or a staging warehouse. querytest
translates the query for a DuckDB or SQLite `connection`, and sends any
other the query as written, so write it in the dialect that engine
speaks and set `source_dialect` to match. A database error comes back as
a `querytest_execution_error` carrying the SQL that failed.

## Test a dbplyr pipeline

dbplyr turns a dplyr pipeline into SQL, and querytest can test that SQL
like any other. Write the pipeline once as a function, render it against
a lazy table with `dbplyr::sql_render()`, and expect the rows the same
pipeline gives on the mock data frame in memory:

``` r

library(dplyr, warn.conflicts = FALSE)

paid_revenue <- function(orders) {
  orders |>
    filter(status == "paid") |>
    group_by(customer_id) |>
    summarise(revenue = sum(amount, na.rm = TRUE))
}

test_that("the dbplyr pipeline agrees with dplyr in memory", {
  orders <- mock_orders()
  lazy <- dbplyr::tbl_lazy(orders, con = dbplyr::simulate_postgres(), name = "orders")
  expect_query_result(
    dbplyr::sql_render(paid_revenue(lazy)),
    list(orders = orders),
    paid_revenue(orders),
    ignore_row_order = TRUE
  )
})
#> Test passed with 1 success 🥇.
```

`ignore_row_order` is there because neither the SQL nor `summarise()`
promises an order. The two sides differ in type (`SUM()` gives a double,
the in-memory sum an integer), which
[`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md)
does not count.

## What a passing test tells you

A passing test says that the query’s logic gives the rows you expected
**on your mock rows**, run on DuckDB (or the database you passed as
`connection`), after translation from `source_dialect`. Some things it
does not say:

- **That the warehouse still has those columns.** The mocks define the
  tables: a column renamed or dropped in production does not fail a test
  whose mock still has it. Run the query against the real schema too, if
  only with `LIMIT 0`, in a test with a `connection` to it.

- **That the dialects agree everywhere.** querytest translates what it
  can and reports what it cannot as translation gaps, but not every
  difference between two engines is known. querytest-py’s documentation
  lists the known ones; for anything that matters, test on the engine
  itself with a `connection`.

- **That the column names match production.** An unquoted alias keeps
  its case in DuckDB and is upper-cased by Snowflake, so
  `SELECT n AS total` gives a column `total` here and `TOTAL` there. R
  code downstream of the query sees different names in the test and in
  production; quote the alias (`AS "total"`) if that code cares.

- **Anything about today.** `current_date` and `now()` read the clock of
  the machine running the test, and querytest cannot stop it. Build the
  mock dates relative to today, so the test holds whichever day it runs:

  ``` r

  orders <- mock_orders(placed = Sys.Date() - c(1, 3, 10, 40))
  ```

  or make the date an input of the query, for example a one-row table
  you mock.

- **Speed, permissions or volume.** Mock rows are few, and the query
  runs on another engine.
