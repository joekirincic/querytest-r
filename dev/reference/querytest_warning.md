# Warnings signalled by querytest

Every warning querytest signals inherits from `querytest_warning`, so
`suppressWarnings(expr, classes = "querytest_warning")` silences them
and
`testthat::expect_warning(expr, class = "querytest_translation_gap_warning")`
tests for one. The more specific classes are:

## Details

- `querytest_translation_gap_warning`:
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
  translated the query to the dialect of the database it runs on, and
  the translation left one or more *translation gaps*, constructs that
  may not keep their meaning, such as an integer division whose operands
  cannot be proven integer, or a seeded `RANDOM(42)` from Snowflake,
  which DuckDB cannot seed. (Their texts are querytest's and those of
  sqlglot, the library it translates with.) One warning is signalled per
  call, naming every gap; its `gaps` field holds them as a character
  vector and `dialect` the dialect the query was translated to. They are
  the same gaps
  [`translation_gaps()`](https://joekirincic.github.io/querytest-r/dev/reference/translation_gaps.md)
  returns, and with `strict_translation = TRUE` they are an error
  instead.
  [`to_sql()`](https://joekirincic.github.io/querytest-r/dev/reference/to_sql.md)
  never signals it: asking for another dialect by name is not a
  surprise.

- `querytest_large_mock_warning`: a mock being rendered has 100,000 rows
  or more. Mocks are meant to be small: one this large is slow to render
  and slower to run, and its SQL may be more than some engines accept in
  one statement. The SQL is still rendered. To test against that much
  data, load it into a table and leave the table unmocked.

- `querytest_timezone_warning`: a mock date-time column (`POSIXct` or
  `POSIXlt`) has no time zone, as with
  `as.POSIXct("2024-01-31 21:00:00")`. Such a value was read in the
  machine's time zone, so the same fixture is a different instant on
  another machine, and a test can pass on a laptop and fail in CI. One
  warning is signalled per call that renders mocks, listing every such
  column of a mock the query uses; its `columns` field holds them as
  `table.column`. Empty and all-`NA` columns are left out. Give the
  column a zone where you build it (`tz = "UTC"`), or label values that
  are already the instants you mean with `attr(x, "tzone") <- "UTC"`; or
  silence it with
  `suppressWarnings(expr, classes = "querytest_timezone_warning")`. See
  the Timestamps and time zones section of
  [`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md).

- `querytest_bigint_precision_warning`:
  [`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
  read back a result with double columns beyond `2^53` while a mock the
  query uses holds `integer64` values that large. A connection that
  returns `BIGINT` as doubles, as the default one does, rounds such
  integers, so the rows may look right and not be. Its `columns` field
  holds the result columns and `mock_columns` the mock columns, as
  `table.column`. Use a connection that returns `integer64`, such as
  `DBI::dbConnect(duckdb::duckdb(bigint = "integer64"))`.

- `querytest_python_version_warning`: the installed querytest Python
  package is newer than this version of the R package was tested with.
  It probably works; the message says how to use a tested version.

- `querytest_not_installed_warning`: when querytest was loaded, Python
  was already running without the querytest Python package. Loading
  still works; the message says what to do, and the first call that
  needs Python is a `querytest_not_installed_error` unless it has been
  fixed by then.

## See also

[querytest_error](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md)
for the errors.

Other querytest API:
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md),
[`dialects`](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md),
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md),
[`querytest_error`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md),
[`querytest_options`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md),
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md),
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
