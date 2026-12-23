
<!-- README.md is generated from README.Rmd, which needs querytest's Python
side to knit. Edit README.Rmd, then run devtools::build_readme(). -->

# querytest <img src="man/figures/logo.png" align="right" height="139" alt="" />

A SQL query can run without an error and still give the wrong answer.
querytest lets you test a query the way you test an R function: write a
few rows for each table it reads, and the rows it should return.

## Install

``` r
# install.packages("pak")
pak::pak("joekirincic/querytest-r@*release")
```

That installs the latest release. For the development version, use
`pak::pak("joekirincic/querytest-r")`.

There is nothing else to set up. The first time you use querytest, it
downloads the Python package that does the rewriting, and Python if you
don’t have it. A Python you have set up yourself comes first, including
a `.venv` in the working directory. To ignore it, put
`RETICULATE_PYTHON=managed` in your `.Renviron`. See
[`?querytest_available`](https://joekirincic.github.io/querytest-r/reference/querytest_available.html)
for more, and for networks that block downloads.

## A first test

This query should count each customer’s orders:

``` r
library(querytest)
library(testthat)

orders_per_customer <- "
  SELECT c.name, COUNT(*) AS orders
  FROM shop.customers AS c
  LEFT JOIN shop.orders AS o ON o.customer_id = c.id
  GROUP BY c.name
  ORDER BY c.name
"
```

``` r
test_that("a customer with no orders counts zero", {
  expect_query_result(
    orders_per_customer,
    mocks = list(
      shop.customers = data.frame(id = 1:2, name = c("Ann", "Bo")),
      shop.orders = data.frame(id = 10:11, customer_id = c(1L, 1L))
    ),
    expected = data.frame(name = c("Ann", "Bo"), orders = c(2L, 0L)),
    source_dialect = "postgres"
  )
})
#> ── Failure: a customer with no orders counts zero ──────────────────────────────
#> The query's rows differ from `expected`.
#> 
#> actual vs expected
#>                 orders
#>   actual[1, ]        2
#> - actual[2, ]        1
#> + expected[2, ]      0
#> 
#>   `actual$orders`: 2.0 1.0
#> `expected$orders`: 2.0 0.0
#> 
#> The rewritten SQL that ran, with the mock rows left out:
#> WITH __qt_mock__shop__customers AS (<2 mock rows>),
#> __qt_mock__shop__orders AS (<2 mock rows>)
#> SELECT
#>   c.name,
#>   COUNT(*) AS orders
#> FROM __qt_mock__shop__customers AS c
#> LEFT JOIN __qt_mock__shop__orders AS o
#>   ON o.customer_id = c.id
#> GROUP BY
#>   c.name
#> ORDER BY
#>   c.name
#> For the full SQL, see `to_sql(analyze(...), "duckdb", pretty = TRUE)`.
#> Error:
#> ! Test failed with 1 failure and 0 successes.
```

The test finds a bug. `COUNT(*)` counts the row that the `LEFT JOIN`
keeps for Bo. Change it to `COUNT(o.id)`, and the test passes.

## How it works

querytest rewrites the query so that each table you mock becomes a CTE
holding your rows. The result is one statement that needs no tables, so
there is no schema to set up and nothing to clean up. By default it runs
on an in-memory DuckDB database, translated from your dialect. Pass
`connection =` to run it on your own DBI connection instead.

| Function                | What it does                                                          |
|-------------------------|-----------------------------------------------------------------------|
| `expect_query_result()` | Compares a query’s rows with the rows you expect, in a testthat test. |
| `run_mocked()`          | Returns the rows.                                                     |
| `render_mocked()`       | Returns the rewritten SQL.                                            |
| `analyze()`             | Says which tables were mocked, without running anything.              |
| `mock_table()`          | Gives a mock’s columns their SQL types, where the data can’t.         |

The first three take `select_cte = "name"`, which tests one CTE of a
longer query.

A table with no mock is a **passthrough table**: it stays in the query
and is read from your `connection`. Without a `connection` there is
nowhere to read it from, so querytest stops with an error that names the
table.

## When to use it

- **Good for:** the logic of a `SELECT` (joins, filters, grouping,
  window functions), on a handful of rows.
- **Not for:** checking the quality of real data, testing statements
  other than `SELECT`, or measuring performance.
- **In a dbt project:** dbt’s own unit tests are the natural choice for
  models.

**How far to trust it.** On DuckDB, a test is as good as the translation
from your dialect. Postgres translations are checked against a real
Postgres. Snowflake, BigQuery and Redshift ones are checked against the
engines’ documentation. Other dialects are mostly unchecked.
[`?dialects`](https://joekirincic.github.io/querytest-r/reference/dialects.html)
has the details and the known problems. For the queries that matter
most, run the same tests on your own database too.

## Where next

- [Getting
  started](https://joekirincic.github.io/querytest-r/articles/querytest.html):
  the example above step by step, column types, and common mistakes.
- [Testing SQL with
  testthat](https://joekirincic.github.io/querytest-r/articles/testing-sql.html):
  a test suite for a project, with `.sql` files and CI.
- [Dialects](https://joekirincic.github.io/querytest-r/reference/dialects.html):
  dialect names, and how well each is supported.
- [Project-wide
  defaults](https://joekirincic.github.io/querytest-r/reference/querytest_options.html)
  and [every
  error](https://joekirincic.github.io/querytest-r/reference/querytest_error.html).

querytest is **experimental**: it may still change before version 1.0.
NEWS lists every change that affects your code, and an argument that was
renamed or removed fails with an error that says what to write instead.

Using Python? See [querytest for
Python](https://joekirincic.github.io/querytest-py/), which does the
rewriting for this package.
