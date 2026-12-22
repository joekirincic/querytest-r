#' querytest: unit-test SQL with mock data frames
#'
#' querytest rewrites a SQL query so that every table you mock is replaced by
#' a CTE built from your rows. The rewritten query is self-contained: no temp
#' tables, no schema setup, no database state to clean up. Run it on an
#' in-memory DuckDB database, on your own DBI connection, or take it away as
#' a string.
#'
#' The rewrite is done by the Python package
#' [querytest](https://github.com/joekirincic/querytest-py) through
#' reticulate. Only your mock data and SQL strings cross into Python: the
#' query itself always runs in R, over DBI, and its results never pass
#' through Python. reticulate sets Python up the first time it is needed: see
#' [querytest_available()].
#'
#' @section The functions:
#' The three core functions have the same names and arguments as in Python
#' querytest:
#'
#' * [run_mocked()] rewrites a query and runs it, returning a data frame.
#' * [render_mocked()] returns the rewritten SQL for you to run yourself.
#' * [analyze()] reports which tables were mocked, which pass through to
#'   the real database, and which mocks matched nothing, without rendering.
#'
#' A mock is a data frame, or a [mock_table()] where a column needs a type its
#' values cannot give. [expect_query_result()] compares a query's rows with
#' the rows you expect, in a testthat test. [to_sql()] and
#' [translation_gaps()] work on the plan [analyze()] returns. Errors are
#' classed conditions, described in [querytest_error].
#'
#' @section Vocabulary:
#' querytest's documentation uses the terms defined in the Python package's
#' [glossary](https://github.com/joekirincic/querytest-py/blob/main/CONTEXT.md):
#' a *mock* stands in for a table; a *passthrough table* is a real table left
#' alone because no mock matched it; an *unused mock* is a mock key that
#' matched no table, usually a typo; a *Rewrite Plan* is what [analyze()]
#' returns.
#'
#' @seealso `vignette("querytest")` to get started, and
#'   `vignette("testing-sql")` for writing testthat tests with querytest.
#' @keywords internal
"_PACKAGE"
