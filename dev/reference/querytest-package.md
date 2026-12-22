# querytest: unit-test SQL with mock data frames

querytest rewrites a SQL query so that every table you mock is replaced
by a CTE built from your rows. The rewritten query is self-contained: no
temp tables, no schema setup, no database state to clean up. Run it on
an in-memory DuckDB database, on your own DBI connection, or take it
away as a string.

## Details

The rewrite is done by the Python package
[querytest](https://github.com/joekirincic/querytest-py) through
reticulate. Only your mock data and SQL strings cross into Python: the
query itself always runs in R, over DBI, and its results never pass
through Python. reticulate sets Python up the first time it is needed:
see
[`querytest_available()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_available.md).

## The functions

The three core functions have the same names and arguments as in Python
querytest:

- [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
  rewrites a query and runs it, returning a data frame.

- [`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
  returns the rewritten SQL for you to run yourself.

- [`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
  reports which tables were mocked, which pass through to the real
  database, and which mocks matched nothing, without rendering.

A mock is a data frame, or a
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
where a column needs a type its values cannot give.
[`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md)
compares a query's rows with the rows you expect, in a testthat test.
[`to_sql()`](https://joekirincic.github.io/querytest-r/dev/reference/to_sql.md)
and
[`translation_gaps()`](https://joekirincic.github.io/querytest-r/dev/reference/translation_gaps.md)
work on the plan
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
returns. Errors are classed conditions, described in
[querytest_error](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md).

## Vocabulary

querytest's documentation uses the terms defined in the Python package's
[glossary](https://github.com/joekirincic/querytest-py/blob/main/CONTEXT.md):
a *mock* stands in for a table; a *passthrough table* is a real table
left alone because no mock matched it; an *unused mock* is a mock key
that matched no table, usually a typo; a *Rewrite Plan* is what
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
returns.

## See also

[`vignette("querytest")`](https://joekirincic.github.io/querytest-r/dev/articles/querytest.md)
to get started, and
[`vignette("testing-sql")`](https://joekirincic.github.io/querytest-r/dev/articles/testing-sql.md)
for writing testthat tests with querytest.

## Author

**Maintainer**: Joe Kirincic <jdkirincic@gmail.com> \[copyright holder\]

Authors:

- Joe Kirincic <jdkirincic@gmail.com> \[copyright holder\]
