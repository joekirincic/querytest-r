# Options for project-level defaults

Set these once for a project, for example in `tests/testthat/setup.R` or
a `.Rprofile`, instead of repeating the same arguments on every call. An
argument you pass always wins over its option.

## Details

- `querytest.source_dialect`: the default `source_dialect` for
  [`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md),
  [`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md),
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
  and
  [`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md).
  Unset by default, so you must pass `source_dialect` or set this;
  querytest never guesses a dialect.

- `querytest.strict`: the default `strict`. **`TRUE` by default**: a
  mock key that matches no table is an error. If you share one fixture
  list across queries, so that keys go unused by design, set
  `options(querytest.strict = FALSE)` or pass `strict = FALSE` on those
  calls.

- `querytest.strict_translation`: the default `strict_translation` of
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
  and
  [`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md),
  `FALSE` by default. With `FALSE`, translation gaps are reported as one
  `querytest_translation_gap_warning` per call; with `TRUE` they are an
  error.

- `querytest.connection`: configures the default in-memory database that
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
  opens when `connection = NULL`. A function of no arguments that
  returns a **DuckDB** connection. It is called once per
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
  call and the connection is disconnected afterwards, so every call
  stays hermetic. Everything else about `connection = NULL` is
  unchanged: the query is still rendered for DuckDB, and every table the
  query reads must still be mocked. To query real tables, pass
  `connection` instead. (It was called `querytest.con`; that name is now
  an error that says so.) Without this option, the default connection
  keeps DuckDB's downloaded extensions where a plain
  [`duckdb::duckdb()`](https://r.duckdb.org/reference/duckdb.html) would
  (see
  [`?duckdb::duckdb_storage`](https://r.duckdb.org/reference/duckdb_storage.html)),
  but without duckdb's storage notice or its offer to create
  `~/.duckdb`. Its session time zone is UTC (see "Timestamps and time
  zones" in
  [`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md));
  a connection from this option is left as the factory makes it. The
  example below leaves the zone alone: pinning it with
  `SET TimeZone = 'UTC'` in the factory makes every call load the ICU
  extension, and fail where it cannot be downloaded.

## In Python querytest

Python querytest has the same four settings, without the prefix, through
`querytest.options()`: `source_dialect`, `strict`, `strict_translation`
and `connection`, with the same defaults and the same precedence (an
argument, then the option, then the built-in default).

## See also

Other querytest API:
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md),
[`dialects`](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md),
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md),
[`querytest_error`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md),
[`querytest_warning`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_warning.md),
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md),
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)

## Examples

``` r
if (FALSE) { # \dontrun{
# tests/testthat/setup.R
options(
  querytest.source_dialect = "postgres",
  querytest.connection = function() {
    # 64-bit integers come back as bit64::integer64 (this needs bit64).
    # `shared_home = FALSE` (duckdb 1.5.5 or later) keeps downloaded
    # extensions in a per-session temporary directory, without duckdb's
    # storage notice; `shared_home = TRUE` keeps them in ~/.duckdb. DuckDB
    # downloads and loads an extension such as ICU when a query needs it.
    DBI::dbConnect(duckdb::duckdb(shared_home = FALSE, bigint = "integer64"))
  }
)
} # }
```
