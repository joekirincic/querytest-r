# Render a plan's rewritten SQL

The R counterpart of Python's `RewritePlan.to_sql()`: renders the query
that
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
analysed, with its mocks injected as CTEs. This is the one place to ask
for the rewritten query in a dialect other than its source, such as the
DuckDB SQL that
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
runs: `to_sql(analyze(sql, mocks, "postgres"), "duckdb")`.

## Usage

``` r
to_sql(plan, target_dialect = NULL, select_cte = NULL, ..., pretty = FALSE)
```

## Arguments

- plan:

  A `querytest_plan` from
  [`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md).

- target_dialect:

  The dialect to render in, named as for `source_dialect`. `NULL`, the
  default, means the plan's `source_dialect`.

- select_cte:

  The name of a top-level CTE whose rows to return instead of the
  query's final `SELECT`.

- ...:

  Must be empty. `pretty` must be named, as it is keyword-only in
  Python's `RewritePlan.to_sql()`.

- pretty:

  If `TRUE`, format the rewritten SQL one clause per line, with each
  mock row on lines of its own, so a snapshot of it diffs readably. The
  query is the same either way.

## Value

A single string.

## Details

Translating is what you asked for here, so translation gaps are not
signalled, as in Python's `RewritePlan.to_sql()`: ask
[`translation_gaps()`](https://joekirincic.github.io/querytest-r/dev/reference/translation_gaps.md)
for them. (Only
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md),
which translates without being asked, warns.)

## See also

Other plan:
[`translation_gaps()`](https://joekirincic.github.io/querytest-r/dev/reference/translation_gaps.md)

## Examples

``` r
plan <- analyze("SELECT * FROM t", list(t = data.frame(x = 1L)), "duckdb")
cat(to_sql(plan, target_dialect = "postgres"))
#> WITH __qt_mock__t AS (SELECT 1 AS x) SELECT * FROM __qt_mock__t AS t
```
