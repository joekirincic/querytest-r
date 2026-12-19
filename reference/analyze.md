# Analyse a query against a set of mocks without rendering it

Parses `sql`, finds its real-table references, and matches them against
`mocks`. The result reports which tables were **mocked**, which were
left as **passthrough**, which mock keys went **unused** (matched no
table, usually a typo), and the query's top-level CTE names. Printing it
is the quickest way to find out why a mock did not apply.

## Usage

``` r
analyze(
  sql,
  mocks,
  source_dialect = getOption("querytest.source_dialect"),
  schemas = NULL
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
  [dialects](https://joekirincic.github.io/querytest-r/reference/dialects.md)
  lists the names and settings. Defaults to the
  `querytest.source_dialect` option; with neither, it is an error (see
  [querytest_options](https://joekirincic.github.io/querytest-r/reference/querytest_options.md)).

- schemas:

  Column types that override the ones querytest infers (see Mocks and
  types): a named list keyed by table name like `mocks` (and matched to
  them the same way), each element a named character vector of SQL types
  written in `source_dialect`, e.g.
  `list(orders = c(placed = "TIMESTAMPTZ", total = "DECIMAL(18, 2)"))`.
  Parameterized and nested types (`"VARCHAR(10)"`, `"TIMESTAMP(3)"`,
  `"INT[]"`, `"STRUCT(a INT)"`) are rendered as written. Type names are
  case-insensitive. To name a type the same way in every dialect, use
  [`querytest_type()`](https://joekirincic.github.io/querytest-r/reference/querytest_type.md)
  in a named list:
  `list(orders = list(id = "INT", placed = querytest_type("DATE")))`. A
  bare `"DECIMAL"` takes the engine's default precision, which on DuckDB
  is `DECIMAL(18,3)` and rounds `0.0001` to `0`: give the precision and
  scale for money.

## Value

A `querytest_plan`: a list with character vectors `mocked`,
`passthrough`, `unused_mocks`, `unused_schemas` (`schemas` keys that
matched no mock; all sorted normalized names) and `cte_names` (in
declaration order); `suggestions`, a named list giving, for each unused
mock that was probably meant for a passthrough table (same table name,
different case, or a near-miss typo), the key(s) that would match it;
plus the `inputs` it was built from. It holds no Python objects, so it
can be saved and reloaded. Use
[`to_sql()`](https://joekirincic.github.io/querytest-r/reference/to_sql.md)
and
[`translation_gaps()`](https://joekirincic.github.io/querytest-r/reference/translation_gaps.md)
on it.

## Details

`analyze()` does not build the mock CTEs, so it reports what matched
even when the mock rows themselves could not be rendered. Unlike
[`render_mocked()`](https://joekirincic.github.io/querytest-r/reference/render_mocked.md)
it has no `strict` argument: it reports facts, and `strict` is a policy
applied on top of them.

## See also

Other querytest API:
[`dialects`](https://joekirincic.github.io/querytest-r/reference/dialects.md),
[`querytest_error`](https://joekirincic.github.io/querytest-r/reference/querytest_error.md),
[`querytest_options`](https://joekirincic.github.io/querytest-r/reference/querytest_options.md),
[`querytest_warning`](https://joekirincic.github.io/querytest-r/reference/querytest_warning.md),
[`render_mocked()`](https://joekirincic.github.io/querytest-r/reference/render_mocked.md),
[`run_mocked()`](https://joekirincic.github.io/querytest-r/reference/run_mocked.md)

## Examples

``` r
plan <- analyze(
  "SELECT * FROM events e JOIN dim_date d ON e.d = d.d",
  mocks = list(events = data.frame(d = 1L), evnets = data.frame(d = 1L)),
  source_dialect = "duckdb"
)
#> Warning: The installed querytest Python package is version 0.3.0, newer than this version of the R package was tested with (>= 0.2.0, < 0.3.0). It probably works. To use a tested version, restart R and first run `reticulate::py_require("querytest<0.3.0")`.
plan
#> <querytest_plan> source dialect: duckdb
#> ! unused mocks: evnets
#>   These mock keys matched no table in the query. Usually a typo.
#>   mocked:       events
#>   passthrough:  dim_date
#>   CTEs:         (none)
```
