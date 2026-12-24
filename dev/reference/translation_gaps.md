# Constructs that would not translate faithfully

The constructs that translating the plan's query to `target_dialect`
could not render faithfully. These are what `strict_translation = TRUE`
errors on, and what a `querytest_translation_gap_warning` from
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
names otherwise.

## Usage

``` r
translation_gaps(plan, target_dialect = NULL)
```

## Arguments

- plan:

  A `querytest_plan` from
  [`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md).

- target_dialect:

  The dialect to translate to, named as for `source_dialect`. `NULL`,
  the default, means the plan's `source_dialect`, for which there are no
  gaps.

## Value

A sorted character vector, empty when there are no gaps.

## Details

A gap is a construct that may not keep its meaning in `target_dialect`,
such as an integer division whose operands cannot be proven integer, or
Snowflake's `RANDOM(42)` ("RANDOM with seed is not supported in
DuckDB"), on mocked columns as on passthrough ones. Their texts are
querytest's and those of sqlglot, the library it translates with. A gap
can depend on a mocked column's type: Snowflake's
`EXTRACT(NANOSECOND FROM tm)` is one for DuckDB when
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
types `tm` as `TIME`. Rendering in the source dialect itself has none.

For how to remove a gap, or accept one in a single test, see [Testing
SQL with
testthat](https://joekirincic.github.io/querytest-r/articles/testing-sql.html).

## See also

Other plan:
[`to_sql()`](https://joekirincic.github.io/querytest-r/dev/reference/to_sql.md)

## Examples

``` r
plan <- analyze("SELECT a / b AS r FROM t", list(), "postgres")
translation_gaps(plan, "duckdb")
#> [1] "integer division not provably faithful: a / b"
```
