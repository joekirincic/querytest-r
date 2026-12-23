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

The three core functions are:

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

- A *mock* is a few rows that stand in for one table of the query.

- The *source dialect* is the kind of SQL the query is written in.

- A *passthrough table* is a table of the query with no mock, left to
  resolve against the database the query runs on.

- An *unused mock* is a mock whose name matches no table in the query,
  usually a typo. *Strict*, the default, makes one an error.

- A *translation gap* is a part of the query that may not keep its
  meaning when it is translated to another dialect.

- A *plan* is what
  [`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
  returns: which tables were mocked, and what was left over.

## See also

[Getting
started](https://joekirincic.github.io/querytest-r/articles/querytest.html),
and [Testing SQL with
testthat](https://joekirincic.github.io/querytest-r/articles/testing-sql.html).
They are also
[`vignette("querytest")`](https://joekirincic.github.io/querytest-r/dev/articles/querytest.md)
and
[`vignette("testing-sql")`](https://joekirincic.github.io/querytest-r/dev/articles/testing-sql.md)
if the package was installed with its vignettes, which an install from
GitHub leaves out.

## Author

**Maintainer**: Joe Kirincic <jdkirincic@gmail.com> \[copyright holder\]

Authors:

- Joe Kirincic <jdkirincic@gmail.com> \[copyright holder\]
