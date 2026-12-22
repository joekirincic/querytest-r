# Report querytest's set-up

Says which Python this R session uses for querytest and why reticulate
chose it, whether it has the querytest Python package, and the versions
that decide what a query rewrites to and returns: the querytest Python
package (beside the range this version of the R package supports),
sqlglot, which does querytest's parsing and translation, and the duckdb
R package with its DuckDB engine. Include it in a bug report, and check
it first when querytest says its Python side is not available.

## Usage

``` r
querytest_sitrep()
```

## Value

A `querytest_sitrep` object: a list of the fields it reports, which
prints as the report.

## Details

Like
[`querytest_available()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_available.md),
it starts Python if Python is not running yet, except under
`R CMD check` as CRAN runs it. It installs nothing beyond what any first
call would.

## Examples

``` r
querytest_sitrep()
#> querytest 0.2.0.9000
#> Python side:         available
#> Python:              /home/runner/.cache/R/reticulate/uv/cache/archive-v0/Q966rk0TjtYZ1XUO/bin/python (3.13)
#>   chosen by:         reticulate's managed environment, from querytest's requirements
#>   RETICULATE_PYTHON: (unset)
#>   querytest needs:   querytest>=0.4.0
#> querytest (Python):  0.4.0; this R package supports >= 0.4.0, < 0.5.0
#> sqlglot:             30.41.0
#> duckdb (R package):  2.0.1, DuckDB v2.0.1
```
