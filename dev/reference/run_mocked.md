# Rewrite a query against mocks, run it, and return the rows

Rewrites `sql` as
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
does, renders it in the dialect of the database it will run on (see The
dialect it renders in), then runs it with
[`DBI::dbGetQuery()`](https://dbi.r-dbi.org/reference/dbGetQuery.html).
The rewrite happens in Python; execution happens in R, and the result
rows never cross into Python.

## Usage

``` r
run_mocked(
  sql,
  mocks,
  source_dialect = getOption("querytest.source_dialect"),
  ...,
  schemas = NULL,
  strict = getOption("querytest.strict", TRUE),
  strict_translation = getOption("querytest.strict_translation", FALSE),
  select_cte = NULL,
  connection = NULL,
  params = NULL,
  pretty = FALSE
)
```

## Arguments

- sql:

  The query under test, as a character vector. A vector longer than one
  is joined with newlines, so `readLines("query.sql")` works.

- mocks:

  A named list of data frames, one per table to mock, each holding that
  table's mock rows (tibbles and data.tables work too). Each name is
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
  shifting a value into the wrong argument.

- schemas:

  Column types that override the ones querytest infers (see Mocks and
  types): a named list keyed by table name like `mocks` (and matched to
  them the same way), each element a named character vector of SQL types
  written in `source_dialect`, e.g.
  `list(orders = c(placed = "TIMESTAMPTZ", total = "DECIMAL(18, 2)"))`.
  Parameterized and nested types (`"VARCHAR(10)"`, `"TIMESTAMP(3)"`,
  `"INT[]"`, `"STRUCT(a INT)"`) are rendered as written. Type names are
  case-insensitive. To name a type the same way in every dialect, use
  [`querytest_type()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_type.md)
  in a named list:
  `list(orders = list(id = "INT", placed = querytest_type("DATE")))`. A
  bare `"DECIMAL"` takes the engine's default precision, which on DuckDB
  is `DECIMAL(18,3)` and rounds `0.0001` to `0`: give the precision and
  scale for money.

- strict:

  If `TRUE`, signal a `querytest_unmocked_table_error` when a mock key
  matched no table in the query, and a `querytest_unused_schema_error`
  when a `schemas` key matched no mock (both usually typos). **`TRUE` by
  default**, as in Python querytest; the `querytest.strict` option
  changes the default. Pass `FALSE` when one shared fixture list is
  meant to cover several queries.

- strict_translation:

  If `TRUE`, signal a `querytest_unfaithful_translation_error` when
  translating the query for the database it runs on leaves a translation
  gap, a construct that may not keep its meaning. If `FALSE` (the
  default, or the `querytest.strict_translation` option), the gaps are
  reported as one `querytest_translation_gap_warning`. See
  [`translation_gaps()`](https://joekirincic.github.io/querytest-r/dev/reference/translation_gaps.md).

- select_cte:

  The name of a top-level CTE whose rows to return instead of the
  query's final `SELECT`.

- connection:

  A [DBI](https://dbi.r-dbi.org/reference/DBI-package.html) connection
  to run the rewritten query on, or `NULL` for a fresh in-memory DuckDB
  database, configured by the `querytest.connection` option if it is set
  (see
  [querytest_options](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md)).
  It also decides the dialect the query is rendered in (see The dialect
  it renders in). Called `connection`, not DBI's usual `con`, because
  the argument has the same name as in Python querytest; `con =` is an
  error that says so.

- params:

  Values for the query's bind parameters, passed unchanged to
  [`DBI::dbGetQuery()`](https://dbi.r-dbi.org/reference/dbGetQuery.html)
  as its `params`: `NULL` (the default) for none, an unnamed list or
  atomic vector for positional placeholders, or a named list for named
  ones. See Bind parameters.

- pretty:

  If `TRUE`, format the SQL that is run one clause per line. Only the
  text sent to the database changes.

## Value

A data frame of result rows, as returned by the DBI driver. If the
database rejects the query, a `querytest_execution_error` carries the
rewritten SQL in its `sql` field and the driver's error in `parent` (see
[querytest_error](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md)).

## Details

Unlike Python querytest's `run_mocked()`, which runs the query through a
Python DB-API connection, this function only shares its name and
arguments: it executes over DBI.

## The dialect it renders in

The connection decides, not an argument:

- `connection = NULL` (a fresh DuckDB database) or a DuckDB connection:
  the query is rendered for DuckDB, so
  `run_mocked(postgres_sql, mocks, "postgres")` translates and runs.

- A SQLite connection (RSQLite's `SQLiteConnection`): rendered for
  SQLite.

- Any other connection: querytest takes it to speak `source_dialect`,
  and nothing is translated. Write `sql` in the dialect of the database
  `connection` reaches.

Only DuckDB and SQLite are recognised, because a driver names a wire
protocol rather than a dialect: RPostgres reaches Postgres and Redshift,
and odbc reaches anything, so guessing from those could translate a
query into the wrong dialect without a word.

When the query is translated, any construct that may not keep its
meaning (a translation gap) is reported as one
`querytest_translation_gap_warning` naming every gap, or as an error
with `strict_translation = TRUE`. To see the SQL that runs, use
`to_sql(analyze(sql, mocks, source_dialect), "duckdb")` (or `"sqlite"`).

## Bind parameters

A query with placeholders runs with `params`, as in Python querytest.
querytest does not read, count or check the values: they go to
[`DBI::dbGetQuery()`](https://dbi.r-dbi.org/reference/dbGetQuery.html)
as they are, and a wrong number or name is the driver's error, as a
`querytest_execution_error`. The placeholders are translated with the
rest of the query: from Postgres, `%s` becomes `?` and `%(name)s`
becomes `$name` on DuckDB and `:name` on SQLite. Any other connection
gets them as written.

duckdb's R driver binds by position only, so on DuckDB, the default
connection included, use positional placeholders (`?`, `$1`, or `%s`
from Postgres) and an unnamed list. This differs from Python querytest,
whose DuckDB driver binds named parameters too, so a test with named
placeholders that passes there fails here. RSQLite takes both, but a
numbered placeholder (`@1`, from Postgres `$1`) needs an unnamed list
too.

    run_mocked(
      "SELECT id FROM orders WHERE amount > %s", list(orders = orders),
      "postgres", params = list(10L)
    )

## The default connection

With `connection = NULL`, a fresh in-memory DuckDB database is opened
for the call and closed afterwards, so every call is hermetic.

An empty DuckDB database has no real tables, so every table the query
reads must be mocked. If one is not, you get a
`querytest_passthrough_error` naming it. Pass your own `connection` to
let unmocked tables resolve against a real database.

Its session time zone is UTC wherever DuckDB's ICU extension is
involved: see "Timestamps and time zones" in
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md).

The default connection returns `BIGINT` results as doubles. For exact
64-bit results, pass
`connection = DBI::dbConnect(duckdb::duckdb(bigint = "integer64"))`, or
configure the default connection project-wide with the
`querytest.connection` option (see
[querytest_options](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md)).

## See also

Other querytest API:
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md),
[`dialects`](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md),
[`querytest_error`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md),
[`querytest_options`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md),
[`querytest_warning`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_warning.md),
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)

## Examples

``` r
run_mocked(
  "SELECT status, SUM(amount) AS total FROM orders GROUP BY status ORDER BY status",
  mocks = list(orders = data.frame(
    status = c("paid", "paid", "refunded"),
    amount = c(10L, 15L, 7L)
  )),
  source_dialect = "postgres"
)
#>     status total
#> 1     paid    25
#> 2 refunded     7
```
