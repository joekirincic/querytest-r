# Getting started with querytest

A SQL query is hard to unit-test because it reads from tables, and
tables live in a database. querytest removes the database from the
picture. You give it a query and a small data frame for each table the
query reads, and it rewrites the query so each of those tables becomes a
CTE holding your rows. The rewritten query depends on nothing but
itself: no temp tables, no schema to create, nothing to clean up.

In querytest’s vocabulary (borrowed from the [Python package’s
glossary](https://github.com/joekirincic/querytest-py/blob/main/CONTEXT.md)),
each data frame is a **mock**, and each table the query reads is either
**mocked** (a mock matched it) or a **passthrough table** (left alone,
to resolve against whatever database runs the query).

## Setup

The rewrite is done by the Python package querytest, through reticulate.
You don’t have to install it: the first querytest call that needs Python
has reticulate download it, and Python itself if necessary. That takes a
few seconds and an internet connection, once.

[`querytest_available()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_available.md)
reports whether the Python side is ready. It never fails, so it is safe
to use anywhere:

``` r

library(querytest)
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

## Your first mocked query

Here is a query that totals orders by status:

``` r

sql <- "
  SELECT status, SUM(amount) AS total
  FROM orders
  GROUP BY status
  ORDER BY status
"
```

To test it, write down a few orders and run the query against them:

``` r

orders <- data.frame(
  status = c("paid", "paid", "refunded"),
  amount = c(10L, 15L, 7L)
)

run_mocked(sql, mocks = list(orders = orders), source_dialect = "postgres")
#>     status total
#> 1     paid    25
#> 2 refunded     7
```

`mocks` is a named list: each name is a table in the query, and each
element is that table’s rows.

With no `connection` argument,
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
opens a fresh in-memory DuckDB database, runs the query there, and
closes it again, so each call starts clean. Because querytest knows the
query is about to meet DuckDB, it also translates it from
`source_dialect` into DuckDB’s dialect.

## What querytest actually runs

[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
stops one step earlier and returns the rewritten query. `pretty = TRUE`
lays it out one clause per line:

``` r

cat(render_mocked(sql, list(orders = orders), "postgres", pretty = TRUE))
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

The `orders` table has become a CTE named `__qt_mock__orders`, built
from your three rows, and the query reads from that instead.

This split is the heart of the R package. Python does the rewrite; R
does the running. Only your mock rows and the SQL string go into Python,
and the query results never pass through it.
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
is the same rewrite, rendered for the database it runs on, followed by
[`DBI::dbGetQuery()`](https://dbi.r-dbi.org/reference/dbGetQuery.html),
so you can always do that second step yourself, on any DBI connection.
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
keeps the query in its source dialect; to render it for DuckDB, use
[`to_sql()`](https://joekirincic.github.io/querytest-r/dev/reference/to_sql.md)
on a plan from
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md):

``` r

con <- DBI::dbConnect(duckdb::duckdb())
#> duckdb keeps downloaded extensions and secrets in a temporary directory:
#> ℹ /tmp/Rtmp1EvvG5/duckdb
#> This is removed when the R session ends.
#> • Extensions are re-downloaded each session.
#> • Secrets are lost.
#> ℹ Run duckdb(shared_home = TRUE) (or create ~/.duckdb) to keep them (suitable for most users).
#> ℹ Run duckdb(shared_home = FALSE) to accept the temporary directory (and silence this message).
#> ℹ See ?duckdb_storage for details and alternatives.
rewritten <- to_sql(analyze(sql, list(orders = orders), "postgres"), "duckdb")
DBI::dbGetQuery(con, rewritten)
#>     status total
#> 1     paid    25
#> 2 refunded     7
```

A plain [`duckdb::duckdb()`](https://r.duckdb.org/reference/duckdb.html)
may print a notice, as here, about where DuckDB keeps the extensions it
downloads;
[`?duckdb::duckdb_storage`](https://r.duckdb.org/reference/duckdb_storage.html)
explains the choices.
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)’s
own connection does not print it.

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

You do not have to mock every table. A table with no mock is left in the
query untouched, a **passthrough table**, and resolves against whatever
database runs the query. That lets you mock the table under test and
leave a stable lookup table real:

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

That is what `strict = TRUE`, the default, means: no mock you pass may
go unused.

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
warns: that construct is a **translation gap**. sqlglot’s own warnings,
such as “RANDOM with seed is not supported in DuckDB”, are translation
gaps too. Each call gives one warning naming all of them:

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

## Testing one CTE at a time

A long query is often a chain of CTEs. `select_cte` returns the rows of
one top-level CTE instead of the final result, so you can test each step
on its own:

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

Next,
[`vignette("testing-sql")`](https://joekirincic.github.io/querytest-r/dev/articles/testing-sql.md)
puts all of this inside testthat tests, and
[`?querytest_options`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md)
shows how to set project-wide defaults.
