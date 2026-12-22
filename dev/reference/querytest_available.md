# Is querytest's Python side available?

Returns `TRUE` if the querytest Python package can be used in this
session, `FALSE` otherwise. It never errors, so it is safe in
`@examplesIf`,
[`testthat::skip_if_not()`](https://testthat.r-lib.org/reference/skip.html),
and your own tests.

## Usage

``` r
querytest_available()
```

## Value

A single logical.

## Details

Finding out starts Python, so the first call can take as long as the
first call to any other querytest function. The exception is
`R CMD check` as CRAN runs it (without the environment variable
`NOT_CRAN=true`): unless Python is already running the answer there is
`FALSE`, so that checking a package that uses querytest downloads
nothing.

## Where Python comes from

There is nothing to install. Loading querytest tells reticulate which
Python packages it needs, with
[`reticulate::py_require()`](https://rstudio.github.io/reticulate/reference/py_require.html),
and the first call that needs Python makes reticulate build an
environment that has them. The first time, it downloads them, and Python
3.12 or later and [uv](https://docs.astral.sh/uv/) if you don't have
them. After that they are cached.

reticulate does this only if you have not chosen a Python yourself. A
Python set with `RETICULATE_PYTHON` or
[`reticulate::use_virtualenv()`](https://rstudio.github.io/reticulate/reference/use_python.html),
an activated virtual environment, a `.venv` in the working directory,
and an environment named `r-querytest` or `r-reticulate` all come first:
see reticulate's [order of
discovery](https://rstudio.github.io/reticulate/articles/versions.html#order-of-discovery).
If querytest is not in the one found, you can either:

- ignore it and let reticulate build an environment: run
  `Sys.setenv(RETICULATE_PYTHON = "managed")` at the start of the R
  session, or put `RETICULATE_PYTHON=managed` in your `.Renviron`; or

- install querytest in it: `reticulate::py_install("querytest>=0.4.0")`.

## Offline and locked-down machines

The first call needs the network, on Windows, macOS and Linux alike: uv,
and Python 3.12 or later where there is none, come from Astral's servers
(see uv's documentation), and the Python packages from PyPI (`pypi.org`,
`files.pythonhosted.org`). Later calls use the cache and need none of
them. Where these hosts are blocked, the first call fails with a
`querytest_not_installed_error` that says reticulate could not start
Python. Two ways round it:

- Point uv at your organisation's package mirror before Python starts,
  e.g. `Sys.setenv(UV_INDEX_URL = "https://pypi.example.com/simple")`,
  so the packages come from there; uv itself and Python still have to
  come from somewhere, or be installed already.

- Install querytest (`pip install "querytest>=0.4.0"`) into a Python
  3.12 or later you already have, from wherever you get Python packages,
  and point `RETICULATE_PYTHON` at that Python.

DuckDB also downloads extensions on first use, from
`extensions.duckdb.org`: `icu` for time zones and `current_date`, `json`
for JSON. A query that needs one fails where that host is blocked,
unless the extension is already installed (see
[`?duckdb::duckdb_storage`](https://r.duckdb.org/reference/duckdb_storage.html)).

## Versions

Each version of the R package needs a minimum version of the Python
package and is tested with it and later versions up to the next minor
release: for 0.4.0, versions 0.4.0 up to (not including) 0.5.0. The
first call that needs Python checks the version in use, which
`querytest_available()` does not. An older one, or one that lacks a
function the R package needs, is a `querytest_python_version_error`; a
newer one, a `querytest_python_version_warning`.

sqlglot, which does querytest's parsing and translation, can change
results as well as formatting from one version to the next, and
querytest asks only for a minimum, so two machines that set Python up
months apart can differ. To hold it still for a project or in CI, ask
reticulate for an exact version before Python starts, for example at the
top of your project's `tests/testthat/setup.R`:
`reticulate::py_require("sqlglot==30.39.0")` (that is reticulate's
managed environment; in a Python you chose, install that version into
it).
[`querytest_sitrep()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_sitrep.md)
shows the versions in use.

## Examples

``` r
querytest_available()
#> [1] TRUE
```
