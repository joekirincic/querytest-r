# Package index

## Rewrite and run

Rewrite a query so its mocked tables become CTEs, and optionally run it.

- [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
  : Rewrite a query against mocks, run it, and return the rows
- [`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
  : Rewrite a query so its mocked tables become CTEs

## Type a mock’s columns

Give a column a SQL type that its values and R class cannot.

- [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
  : Attach column types to a mock's rows

- [`querytest_type()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_type.md)
  :

  Name a SQL type for
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md),
  independent of the dialect

## Test

Assert on a query’s rows inside testthat.

- [`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md)
  : Expect a query to return the given rows

## Inspect a rewrite

See what a rewrite matched, without running it.

- [`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
  : Analyze a query against a set of mocks without rendering it
- [`to_sql()`](https://joekirincic.github.io/querytest-r/dev/reference/to_sql.md)
  : Render a plan's rewritten SQL
- [`translation_gaps()`](https://joekirincic.github.io/querytest-r/dev/reference/translation_gaps.md)
  : Constructs that would not translate faithfully

## Errors and warnings

The classed conditions querytest signals, for tryCatch() and testthat.

- [`querytest_error`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md)
  [`querytest_conditions`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md)
  : Conditions signalled by querytest
- [`querytest_warning`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_warning.md)
  : Warnings signalled by querytest

## Configure

Project-wide defaults, and querytest’s Python side.

- [`querytest_options`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md)
  : Options for project-level defaults
- [`dialects`](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md)
  : Dialect names and settings
- [`querytest_available()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_available.md)
  : Is querytest's Python side available?
- [`querytest_sitrep()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_sitrep.md)
  : Report querytest's set-up
