# Getting started with querytest

A SQL query can run without an error and still give the wrong answer.
This page takes a query with a bug to a passing test. It needs no
database.

There is nothing to set up first. The first time you use querytest, it
downloads the Python package that does the rewriting, and Python itself
if you don’t have it. That takes a few seconds, once. If it can’t, see
[If Python can’t be set up](#if-python-cant-be-set-up).

``` r

library(querytest)
library(testthat)
```

## A query with a bug

This query should list every customer with their number of orders:

``` r

orders_per_customer <- "
  SELECT c.name, COUNT(*) AS orders
  FROM shop.customers AS c
  LEFT JOIN shop.orders AS o ON o.customer_id = c.id
  GROUP BY c.name
  ORDER BY c.name
"
```

For most customers it is right. For a customer with no orders it is
wrong.

## Write the rows that expose it

Two customers are enough: Ann with two orders, and Bo with none.

``` r

mocks <- list(
  shop.customers = data.frame(id = 1:2, name = c("Ann", "Bo")),
  shop.orders = data.frame(id = 10:11, customer_id = c(1L, 1L))
)
```

Each element of the list is a **mock**: a few rows that stand in for one
table of the query. Its name is the table’s name as the query writes it,
so `shop.orders` here, not `orders`. A mock needs only the columns the
query reads.

## Run the test

[`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md)
runs the query on the mocks and compares the rows it returns with the
ones you expect:

``` r

test_that("a customer with no orders counts zero", {
  expect_query_result(
    orders_per_customer,
    mocks,
    data.frame(name = c("Ann", "Bo"), orders = c(2L, 0L)),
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

The test fails: Bo has one order in the result instead of none. The
`LEFT JOIN` keeps Bo as a row with no order in it, and `COUNT(*)` counts
that row.

`source_dialect` is the **source dialect**, the kind of SQL the query is
written in. querytest never guesses it.
[`?dialects`](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md)
lists the names.

## Fix the query

Count orders instead of rows. `COUNT(o.id)` skips the row where `o.id`
is `NULL`:

``` r

orders_per_customer <- "
  SELECT c.name, COUNT(o.id) AS orders
  FROM shop.customers AS c
  LEFT JOIN shop.orders AS o ON o.customer_id = c.id
  GROUP BY c.name
  ORDER BY c.name
"

test_that("a customer with no orders counts zero", {
  expect_query_result(
    orders_per_customer,
    mocks,
    data.frame(name = c("Ann", "Bo"), orders = c(2L, 0L)),
    source_dialect = "postgres"
  )
})
#> Test passed with 1 success 🥳.
```

That is the whole idea.
[`vignette("testing-sql")`](https://joekirincic.github.io/querytest-r/dev/articles/testing-sql.md)
shows how to set up a suite of such tests for a project. The rest of
this page is about what querytest does, and what to do when a query
needs more.

## Get the rows themselves

[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
returns the rows instead of comparing them, which is handy while you
write a query. This one totals orders by status:

``` r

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

## Test one step of a longer query

A long query is often a chain of CTEs. `select_cte` returns the rows of
one top-level CTE instead of the final result, so you can test each step
on its own.
[`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md)
takes it too:

``` r

staged <- "
  WITH paid AS (SELECT * FROM orders WHERE status = 'paid')
  SELECT SUM(amount) AS total FROM paid
"
run_mocked(staged, list(orders = orders), "duckdb", select_cte = "paid")
#>   status amount
#> 1   paid     10
#> 2   paid     15
```

## What querytest runs

querytest turns each mock into a CTE at the top of the query, and points
the query at those CTEs instead of the real tables. This is the query
that totals orders by status, as it ran:

``` r

plan <- analyze(sql, list(orders = orders), "postgres")
rewritten <- to_sql(plan, "duckdb", pretty = TRUE)
cat(rewritten)
#> WITH __qt_mock__orders AS (
#>   SELECT
#>     'paid' AS status,
#>     10 AS amount
#>   UNION ALL
#>   SELECT
#>     'paid' AS status,
#>     15 AS amount
#>   UNION ALL
#>   SELECT
#>     'refunded' AS status,
#>     7 AS amount
#> )
#> SELECT
#>   status,
#>   SUM(amount) AS total
#> FROM __qt_mock__orders AS orders
#> GROUP BY
#>   status
#> ORDER BY
#>   status
```

The result is one statement that depends on nothing but itself. Python
does the rewrite, and R runs the query: only your mock rows and the SQL
go into Python, and the results never pass through it. So you can do the
second step yourself, on any DBI connection (duckdb may print a notice
about where it keeps its extensions):

``` r

con <- DBI::dbConnect(duckdb::duckdb())
DBI::dbGetQuery(con, rewritten)
#>     status total
#> 1     paid    25
#> 2 refunded     7
```

With no `connection`,
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
and
[`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md)
run the query on a new in-memory DuckDB database and close it again. The
query is written for Postgres, so querytest translates it to DuckDB
first. Now and then it can’t promise that a part of a query keeps its
meaning in translation. That is a **translation gap**, and querytest
warns with the part’s name: see [Dialects](#dialects).

[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
returns the rewritten query in its source dialect, for your own
database.

## Table names

A mock’s name is matched to the query’s tables the way the dialect
matches identifiers, so an unquoted `Orders` and `orders` are the same
table in Postgres. Two cases need the name written out in full:

- **A schema-qualified table** needs its qualified name:
  `analytics.orders` is mocked by `"analytics.orders"`, not `"orders"`.
  Snowflake and BigQuery names often have three parts, such as
  `"prod_db.analytics.orders"`.
- **A quoted identifier** needs its quotes in the name: a Postgres
  `"Orders"` is mocked by `'"Orders"'`.

Columns can be qualified with the table, as `orders.id` or
`analytics.orders.id`, against a mocked table as against a real one. If
you get a table name wrong, querytest suggests the name that would have
matched:

``` r

run_mocked(
  "SELECT COUNT(*) AS n FROM analytics.orders",
  list(orders = orders),
  "postgres"
)
#> Error in `run_mocked()`:
#> ! strict mode: mock keys that matched no table: orders
#> mock `orders` matched no table; did you mean `analytics.orders`?
#> With `strict = FALSE` (or `options(querytest.strict = FALSE)`), unused mocks are allowed, so a shared fixture list can be passed whole.
```

``` r

run_mocked(
  "SELECT COUNT(*) AS n FROM analytics.orders",
  list("analytics.orders" = orders),
  "postgres"
)
#>   n
#> 1 3
```

## Passthrough tables

A table with no mock is a **passthrough table**: it stays in the query
as it is, and resolves against whatever database runs the query. That
lets you mock the table under test and leave a stable lookup table real:

``` r

DBI::dbWriteTable(con, "statuses", data.frame(
  status = c("paid", "refunded"),
  label = c("Paid", "Refunded")
))

run_mocked(
  "SELECT s.label, SUM(o.amount) AS total
   FROM orders o JOIN statuses s USING (status)
   GROUP BY s.label ORDER BY s.label",
  list(orders = orders),
  "duckdb",
  connection = con
)
#>      label total
#> 1     Paid    25
#> 2 Refunded     7
```

With the default connection there are no real tables to pass through to,
so querytest stops with a `querytest_passthrough_error` naming the table
you forgot to mock:

``` r

run_mocked(
  "SELECT * FROM orders o JOIN statuses s USING (status)",
  list(orders = orders),
  "duckdb"
)
#> Error in `run_mocked()`:
#> ! The query reads table(s) with no mock: `statuses`. With `connection = NULL` the query runs on an empty in-memory DuckDB database, so every table must be mocked. Add a mock, or pass a `connection` where the table exists.
```

## Unused mocks, and `strict`

A mock whose name matches no table is an **unused mock**. It is almost
always a typo, and it is dangerous: if the real table exists on your
connection, the query would quietly read it instead of your mock. So by
default an unused mock is an error, a `querytest_unmocked_table_error`:

``` r

DBI::dbWriteTable(con, "orders", data.frame(
  status = "paid",
  amount = 1000L
))

# Typo: "ordrs" instead of "orders"
run_mocked(sql, list(ordrs = orders), "duckdb", connection = con)
#> Error in `run_mocked()`:
#> ! strict mode: mock keys that matched no table: ordrs
#> mock `ordrs` matched no table; did you mean `orders`?
#> With `strict = FALSE` (or `options(querytest.strict = FALSE)`), unused mocks are allowed, so a shared fixture list can be passed whole.
```

That check is called **strict**: with `strict = TRUE`, the default, no
mock you pass may go unused.

Sometimes keys go unused on purpose, such as one shared list of fixtures
passed to several queries. Pass `strict = FALSE` for those calls, or set
`options(querytest.strict = FALSE)`. But know what you give up. With
`strict = FALSE`, the typo above reads the real table, and the answer is
confidently wrong:

``` r

run_mocked(sql, list(ordrs = orders), "duckdb", connection = con, strict = FALSE)
#>   status total
#> 1   paid  1000
```

That total came from the real `orders` table, not the three mock rows.

The two error names mirror the Python package and are easy to mix up, so
in terms of what happened:

- `querytest_unmocked_table_error`: **a mock you passed matched no
  table**.
- `querytest_passthrough_error`: **a table the query reads has no
  mock**, and with the default connection there is nowhere else to find
  it.

## Types: what your columns become

A column’s SQL type comes from its values. Where there are no values to
read, or a value has no literal form of its own, it comes from the
column’s R class. So dates, date-times and empty tables need no setup:

``` r

events <- data.frame(
  user_id = c(1L, 1L, 2L),
  happened = as.Date(c("2024-01-30", "2024-02-02", "2024-02-10"))
)

run_mocked(
  "SELECT user_id, MAX(happened) AS last_seen FROM events GROUP BY user_id ORDER BY user_id",
  list(events = events),
  "duckdb"
)
#>   user_id  last_seen
#> 1       1 2024-02-02
#> 2       2 2024-02-10

run_mocked(sql, list(orders = orders[0, ]), "postgres")
#> [1] status total 
#> <0 rows> (or 0-length row.names)
```

A `Date` column becomes `DATE`, a `POSIXct` `TIMESTAMP`, a
[`bit64::integer64`](https://bit64.r-lib.org/reference/bit64-package.html)
`BIGINT`; in an empty mock, an integer column is `INT`, a double
`DOUBLE`, character or factor `VARCHAR` and logical `BOOLEAN`.

Two cases need a moment’s thought.

**`1` is a double in R.** A double column becomes a `DOUBLE`, and an
integer column an integer literal. If the difference matters to your
query, for instance in integer division, write `1L` or `1:3`:

``` r

run_mocked(
  "SELECT typeof(a) AS a, typeof(b) AS b FROM t",
  list(t = data.frame(a = 1, b = 1L)),
  "duckdb"
)
#>        a       b
#> 1 DOUBLE INTEGER
```

**A column of bare `NA` has no type.** `NA` on its own is logical in R,
and querytest will not guess that you meant a missing string. It lists
every such column at once:

``` r

coupons <- data.frame(order_id = 1:2, code = NA)
run_mocked("SELECT * FROM coupons", list(coupons = coupons), "duckdb")
#> Error in `run_mocked()`:
#> ! 1 mock column is entirely NA, so its type cannot be inferred:
#>   * coupons.code
#> Either type the NA (for example `NA_character_`, `NA_integer_`, `as.Date(NA)`),
#> or give it a type with `mock_table()`, added to any the mock already has:
#>   mocks = list(coupons = mock_table(df, types = list(code = "<TYPE>")))
```

Type the `NA` (`NA_character_`, `NA_integer_`, `as.Date(NA)`), or give
the column a type with
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
as the message suggests (below):

``` r

coupons$code <- NA_character_
run_mocked("SELECT * FROM coupons", list(coupons = coupons), "duckdb")
#>   order_id code
#> 1        1 <NA>
#> 2        2 <NA>
```

### Pinning a type with `mock_table()`

Most mocks are plain data frames. Where a column needs a type its values
cannot give, such as an exact `DECIMAL`, a `TIMESTAMPTZ` or an
entirely-`NA` column, wrap that mock’s data frame in
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md).
Its `types` is a [`list()`](https://rdrr.io/r/base/list.html) mapping
column names to SQL types, written as you would in SQL, parameters
included; the other mocks stay as they are:

``` r

run_mocked(
  "SELECT typeof(amount) AS amount, typeof(order_id) AS order_id FROM orders",
  list(orders = mock_table(
    data.frame(order_id = 3e9, amount = 10.25),
    types = list(amount = "DECIMAL(18, 2)", order_id = "BIGINT")
  )),
  "duckdb"
)
#>          amount order_id
#> 1 DECIMAL(18,2)   BIGINT
```

Give a `DECIMAL` its precision and scale. A bare `DECIMAL` takes the
engine’s default: on DuckDB that is `DECIMAL(18,3)`, which rounds
`0.0001` to `0`.

The data frame decides which columns the mock has, and `types` entries
for other columns are ignored. So if you keep the column types of your
warehouse in one list, pass a table’s whole entry and let the mock fill
in only the columns the test needs:

``` r

warehouse <- list(
  orders = list(order_id = "BIGINT", amount = "DECIMAL(18, 2)", placed = "TIMESTAMPTZ")
)
plan <- analyze(
  "SELECT SUM(amount) AS total FROM orders",
  list(orders = mock_table(data.frame(amount = 10.25), types = warehouse[["orders"]])),
  "duckdb"
)
plan$ignored_types
#> $orders
#> [1] "order_id" "placed"
```

If `types` names none of the data frame’s columns, running the query is
an error, because they are most likely another table’s types.

An empty mock needs no `types` when the data frame has its columns, like
`orders[0, ]` above. An empty
[`data.frame()`](https://rdrr.io/r/base/data.frame.html) has none, so it
takes every column from `types`:

``` r

run_mocked(
  "SELECT * FROM orders",
  list(orders = mock_table(data.frame(), types = warehouse[["orders"]])),
  "duckdb"
)
#> [1] order_id amount   placed  
#> <0 rows> (or 0-length row.names)
```

[`?mock_table`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
has the full rules, including how a dialect’s upper and lower case
affect which name matches which column.

### Timestamps

A `POSIXct` is an instant, and querytest writes it into the SQL on the
**UTC** clock, on every machine, so the rewritten query never depends on
your computer’s time zone. It comes back as the same instant. A
`TIMESTAMP` column therefore holds the UTC wall clock, which matters
when a query buckets by day:

``` r

late_order <- data.frame(
  placed = as.POSIXct("2024-01-31 23:30:00", tz = "America/New_York")
)
run_mocked("SELECT CAST(placed AS DATE) AS day FROM orders", list(orders = late_order), "postgres")
#>          day
#> 1 2024-02-01
```

Half past eleven in New York is already February in UTC. When the wall
clock matters, build fixtures with `tz = "UTC"`. Always give a fixture a
time zone: `as.POSIXct("2024-01-31 23:30:00")`, with none, is read in
your computer’s zone, so it is a different instant on a colleague’s
machine or in CI, and querytest warns about such a column with a
`querytest_timezone_warning`.

For a `TIMESTAMPTZ` column, give its type with
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md);
DuckDB’s time-zone functions also need its ICU extension, which may not
be installable offline. The default connection runs them in UTC on every
machine, as Python querytest’s does.

## Reading a plan

When a mock does not seem to apply,
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
shows what querytest matched, without rendering or running anything:

``` r

plan <- analyze(
  "SELECT s.label, SUM(o.amount) AS total
   FROM orders o JOIN statuses s USING (status)
   GROUP BY s.label",
  list(ordrs = orders),
  "duckdb"
)
plan
#> <querytest_plan> source dialect: duckdb
#> ! unused mocks: ordrs
#>   These mock keys matched no table in the query. Usually a typo.
#>   mock `ordrs` matched no table; did you mean `orders`?
#>   mocked:       (none)
#>   passthrough:  orders, statuses
#>   CTEs:         (none)
```

Unused mocks come first, with a suggestion where there is a likely one,
because they are the usual answer to “why didn’t my mock apply”. Any
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
`types` names that matched no column are listed next. The plan is an
ordinary R list holding no Python objects, so you can test against its
parts, save it, and reload it:

``` r

plan$unused_mocks
#> [1] "ordrs"
plan$passthrough
#> [1] "orders"   "statuses"
```

## Dialects

`source_dialect` is the dialect the query is written in. querytest never
guesses it, because a wrong dialect tends to parse fine and mean
something else. Pass it on each call, or set it once for a project with
`options(querytest.source_dialect = "postgres")`.
[`?dialects`](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md)
lists the names and the settings a name can carry, and a misspelled one
gets a suggestion.

querytest does not know every dialect equally well. Postgres is checked
against a real PostgreSQL; Snowflake, BigQuery and Redshift are checked
against their documentation; every other dialect, including SQL Server
(`"tsql"`) and Databricks, is translated by sqlglot with little or no
checking, so a query may fail to run or return a different answer from
your engine without a warning.
[`?dialects`](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md)
says what a passing test rests on for each group and lists the known
problems.

[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
renders the rewritten query for the database it runs on, and the
connection decides which dialect that is: DuckDB with no `connection` or
a DuckDB one, SQLite with a SQLite one, and `source_dialect`,
untranslated, with any other. A driver such as RPostgres or odbc does
not say which dialect its database speaks, so querytest does not guess.
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
always renders in `source_dialect`, and
[`to_sql()`](https://joekirincic.github.io/querytest-r/dev/reference/to_sql.md)
renders a plan in any dialect you name.

Translation is done by sqlglot, with targeted fixes where its output
would change a query’s meaning. Integer division is the classic case: in
Postgres `7 / 2` is `3`, in DuckDB it is `3.5`. querytest rewrites the
division when it can prove both sides are integers, from your mock rows
or their types:

``` r

run_mocked(
  "SELECT a / b AS ratio FROM t",
  list(t = data.frame(a = 7L, b = 2L)),
  "postgres"
)
#>   ratio
#> 1     3
```

When it cannot prove that, such as when the columns come from a
passthrough table, it leaves the construct alone and
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
warns of a translation gap. sqlglot’s own warnings, such as “RANDOM with
seed is not supported in DuckDB”, are translation gaps too. Each call
gives one warning naming all of them:

``` r

DBI::dbWriteTable(con, "real_table", data.frame(a = 7L, b = 2L))
run_mocked("SELECT a / b AS ratio FROM real_table", list(), "postgres", connection = con)
#> Warning in run_mocked("SELECT a / b AS ratio FROM real_table", list(),
#> "postgres", : run_mocked() runs this query on your DuckDB connection, so it
#> translated it from postgres to duckdb, and these constructs may not keep their
#> postgres meaning: integer division not provably faithful: a / b. Pass
#> `strict_translation = TRUE` to raise instead, or `connection =` to a postgres
#> database to run it untranslated.
#>   ratio
#> 1   3.5
```

The real table’s `7 / 2` came back as `3.5`, DuckDB’s answer, where
Postgres would say `3`. `strict_translation = TRUE` on
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
makes translation gaps an error, and
[`translation_gaps()`](https://joekirincic.github.io/querytest-r/dev/reference/translation_gaps.md)
lists them for a plan.
[`to_sql()`](https://joekirincic.github.io/querytest-r/dev/reference/to_sql.md)
does not warn: when you name the dialect yourself, the translation is no
surprise.

## When something goes wrong

Every querytest error is a condition inheriting from `querytest_error`,
with a specific class for each kind of failure, so you can catch the
ones you expect and test for them precisely:

``` r

result <- tryCatch(
  run_mocked(sql, list(ordrs = orders), "duckdb"),
  querytest_unmocked_table_error = function(e) "caught the typo"
)
result
#> [1] "caught the typo"
```

When the database rejects the rewritten query, the error is a
`querytest_execution_error`. Its message names your tables rather than
querytest’s internal CTE names, and adds a hint when one is reliable.
The condition carries the rewritten SQL in `sql`, the driver’s own error
in `parent`, and the hint in `hint`:

``` r

run_mocked("SELECT status, SUM(amont) AS total FROM orders GROUP BY status", list(orders = orders), "duckdb")
#> Error in `run_mocked()`:
#> ! The database could not run the rewritten query:
#> Binder Error: Referenced column "amont" not found in FROM clause!
#> Candidate bindings: "amount", "status"
#> 
#> LINE 1: ... SELECT 'refunded' AS status, 7 AS amount) SELECT status, SUM(amont) AS total FROM orders AS orders GROUP BY...
#>                                                                          ^^^^^
#> ℹ Context: rapi_prepare
#> ℹ Error type: BINDER
#> Hint: No mock has a column `amont`. If the query reads it from a mocked table, add it to that mock. Mocked: `orders` (`status`, `amount`).
#> The rewritten SQL is in the error's `sql` field.
```

[`?querytest_error`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md)
lists every class.

### If Python can’t be set up

[`querytest_available()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_available.md)
reports whether the Python side is ready. It never fails, so it is safe
to use anywhere:

``` r

querytest_available()
#> [1] TRUE
```

If you have chosen a Python yourself, for example by activating a
virtual environment, reticulate uses that one and installs nothing in
it. Without querytest in it, querytest functions stop and tell you your
options:

    Error in `run_mocked()`:
    ! The querytest Python package could not be loaded from the Python that
      reticulate is using: ModuleNotFoundError: No module named 'querytest'
    * Python: /project/.venv/bin/python (chosen by VIRTUAL_ENV)
    * To let reticulate set up Python instead, restart R and first run
      `Sys.setenv(RETICULATE_PYTHON = "managed")`.
    * To keep this Python, which must be 3.12 or later, run
      `reticulate::py_install("querytest>=0.4.0")`.

See
[`?querytest_available`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_available.md)
for more.

### Current limits

- **One statement per call.** More than one raises a
  `querytest_multiple_statements_error`; a trailing `;` or comment is
  fine. Run setup statements, such as `CREATE TEMP TABLE`, yourself on
  your `connection` first.
- **SELECT statements only.** querytest tests a `SELECT` (with or
  without `WITH`), a set operation such as `UNION`, or `VALUES`.
  Anything else, such as `CREATE TABLE ... AS SELECT` or
  `INSERT ... SELECT`, raises a `querytest_unsupported_statement_error`:
  pass the `SELECT` on its own.
- **Mixed-case mock column names on case-folding engines.** A column you
  refer to as `"OrderId"` in Postgres or Snowflake needs the double
  quotes in the mock’s column name too, as in
  `data.frame('"OrderId"' = 1L, check.names = FALSE)`. querytest then
  quotes the name in the rewritten SQL. Without them the mock column is
  unquoted, and the engine folds its case.
- **Mocks are meant to be small.** Every mock row becomes a line of SQL,
  so a handful of rows that exercise the logic is the intended use.
  Rendering stays fast well beyond that, but the database still has to
  run the statement, and some engines cap its size. SQLite takes at most
  500 rows in one mock (more is a `querytest_mock_too_large_error`);
  Snowflake and BigQuery recommend statements under 1 MB, a few thousand
  rows. A mock of 100,000 rows or more draws a
  `querytest_large_mock_warning`. To test against that much data, load
  it into a table on your `connection` and leave the table unmocked.

## Common mistakes

These give no error, or an error that doesn’t say how to fix them:

| What you see | What to do |
|----|----|
| The database can’t compare text with a date, or finds no such date function | Write dates with [`as.Date()`](https://rdrr.io/r/base/as.Date.html), not as strings. |
| A query that uses `CURRENT_DATE` returns no rows | Set the mock’s dates relative to today, such as `Sys.Date() - 3`. |
| A test passes on some runs and fails on others | Add an `ORDER BY` to the query, or pass `ignore_row_order = TRUE`. |
| A division gives a fraction where Postgres gives a whole number | Write whole numbers as integers: `7L`, not `7`. |
| `MAX` or a sort puts `"9"` above `"10"` | Write numbers as numbers, not as strings. |
| A date-time in the expected rows is hours off on another machine | Give it a time zone: `as.POSIXct("2024-01-31 23:30", tz = "UTC")`. |
| A column’s type in [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md) has no effect | Look for a misspelled column name in `analyze(...)$ignored_types`. |
| The test passes, but the query is wrong in production | Add rows that make it go wrong: a duplicate, an `NA`, a row with no match. |

Next,
[`vignette("testing-sql")`](https://joekirincic.github.io/querytest-r/dev/articles/testing-sql.md)
shows how to set up tests like these for a project, and
[`?querytest_options`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md)
how to set defaults for all of them.
