# querytest

Unit-test SQL in R by replacing real tables with mock data frames.

querytest rewrites a query so every table you mock becomes a CTE built from your
rows. The rewritten query is self-contained: no temp tables, no schema setup, no
database to clean up. The rewrite is done by the Python package
[querytest](https://github.com/joekirincic/querytest-py) through
[reticulate](https://rstudio.github.io/reticulate/). Execution happens in R,
over DBI, on an in-memory DuckDB database by default.

> **Status: proof of concept.** The API mirrors Python querytest and is usable,
> but expect it to change.

## Installation

```r
# install.packages("pak")
pak::pak("joekirincic/querytest-r")

# Once per machine: create a Python environment with querytest in it.
# Needs Python >= 3.14.3; if you have uv (https://docs.astral.sh/uv/),
# it fetches one for you.
querytest::install_querytest()
```

Restart R after installing. `querytest_available()` tells you whether the Python
side is ready.

## Usage

```r
library(querytest)

sql <- "
  SELECT status, SUM(amount) AS total
  FROM orders
  GROUP BY status
  ORDER BY status
"

orders <- data.frame(
  status = c("paid", "paid", "refunded"),
  amount = c(10L, 15L, 7L)
)

run_mocked(sql, mocks = list(orders = orders), source_dialect = "postgres")
#>     status total
#> 1     paid    25
#> 2 refunded     7
```

In a testthat test:

```r
test_that("refunds are totalled separately", {
  out <- run_mocked(sql, list(orders = orders), "postgres")
  expect_equal(out$total, c(25, 7))
})
```

The three core functions mirror Python querytest:

| Function | Does |
| --- | --- |
| `render_mocked()` | Returns the rewritten SQL as a string. Run it yourself. |
| `run_mocked()` | Rewrites and runs it, returning a data frame. With no `con`, uses a fresh in-memory DuckDB and translates the query to DuckDB's dialect. |
| `analyze()` | Reports which tables were mocked, which pass through, and which mock keys matched nothing. Print it when a mock does not seem to apply. |

`to_sql()` and `translation_gaps()` work on the plan `analyze()` returns.

### Types

Mock columns go to SQL by their R type. Two things catch people out:

- **`1` is a double in R**, so it becomes a decimal literal. Write `1L` or `1:3`
  for integers, or pin the type with `schemas`.
- **Dates and date-times need a schema entry**, as in Python querytest:

```r
run_mocked(
  "SELECT MAX(placed) AS last FROM orders",
  mocks = list(orders = data.frame(placed = as.Date(c("2024-01-31", "2024-02-29")))),
  source_dialect = "duckdb",
  schemas = list(orders = c(placed = "DATE"))
)
```

Type names are sqlglot types, written as you would in SQL (`"INTEGER"`,
`"VARCHAR"`, `"TIMESTAMP"`, and so on).

### Errors

Every error inherits `querytest_error`, with a specific class for each failure,
such as `querytest_missing_schema_error` or `querytest_unmocked_table_error`. See
`?querytest_error`.
