# Dialect names and settings

querytest reads your SQL in the dialect you name. Every function that
takes SQL takes that name as `source_dialect`, and
[`to_sql()`](https://joekirincic.github.io/querytest-r/dev/reference/to_sql.md)
and
[`translation_gaps()`](https://joekirincic.github.io/querytest-r/dev/reference/translation_gaps.md)
take the name of a dialect to render in. A dialect is named by a
lower-case string such as `"postgres"`, `"bigquery"` or `"snowflake"`,
optionally followed by settings. querytest parses and translates SQL
with sqlglot, and the names and settings on this page are sqlglot's.

## Dialect names

With the version of sqlglot that querytest uses now, the names are:
`"athena"`, `"bigquery"`, `"clickhouse"`, `"databricks"`, `"dax"`,
`"doris"`, `"dremio"`, `"drill"`, `"druid"`, `"duckdb"`, `"dune"`,
`"exasol"`, `"fabric"`, `"hive"`, `"materialize"`, `"mysql"`,
`"oracle"`, `"postgres"`, `"presto"`, `"prql"`, `"redshift"`,
`"risingwave"`, `"singlestore"`, `"snowflake"`, `"solr"`, `"spark"`,
`"spark2"`, `"sqlite"`, `"starrocks"`, `"tableau"`, `"teradata"`,
`"trino"` and `"tsql"` (SQL Server).
[`querytest_sitrep()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_sitrep.md)
shows the sqlglot version in use.

Name the dialect the SQL is written for, not the engine the test runs
on: a Postgres query is `"postgres"` even when it runs on DuckDB, and
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
translates it for the engine. Names are case-sensitive: write
`"postgres"`, not `"postgresql"` or `"Postgres"`, and `"tsql"` for SQL
Server. An unknown name is a `querytest_invalid_argument_error` that
suggests the nearest names, checked before anything is rewritten.

## How well each dialect is supported

querytest accepts every name above, but it does not know every dialect
equally well. sqlglot does the translation. On top of that, querytest
corrects or reports the differences between engines that it knows of.
How much a passing test tells you depends on which group your dialect is
in:

- **Run as written**: `"duckdb"`; `"sqlite"` on an RSQLite connection;
  any dialect on a `connection` to your own database. Nothing is
  translated. The engine runs your SQL.

- **Checked against the engine**: `"postgres"`. querytest's own tests
  run the same queries on PostgreSQL 16 and compare the results.

- **Checked against the documentation**: `"snowflake"`, `"bigquery"` and
  `"redshift"`. The corrections are written from each engine's
  documentation and from expected results worked out by hand. They have
  not been run on the engine.

- **Translated only**: every other name, including `"tsql"` (SQL
  Server), `"databricks"`, `"spark"`, `"mysql"`, `"oracle"` and
  `"trino"`. This is sqlglot's translation, with few corrections from
  querytest or none. Nobody has compared the results with the engine.

In the first three groups, a difference querytest doesn't know of can
still pass silently, but the common ones are corrected or reported. In
the last group, expect some queries that cannot run on DuckDB and some
that run and return a different answer from your engine, with no
translation gap reported.

## Known problems

These are open at the time of the first release. The issue trackers have
the current list.

Snowflake:

- A JSON path read as a string keeps its JSON quotes:
  `PARSE_JSON(p):status::STRING` returns `'"OK"'`, not `'OK'`
  ([querytest-py#79](https://github.com/joekirincic/querytest-py/issues/79)).

- Division of a `NUMBER` keeps its scale in Snowflake (`1 / 3` is
  `0.333333`) and is a double on DuckDB
  ([querytest-py#74](https://github.com/joekirincic/querytest-py/issues/74)).

Databricks and Spark:

- The JSON path problem above, for `payload:plan`
  ([querytest-py#79](https://github.com/joekirincic/querytest-py/issues/79)).

- `percentile` and `percentile_approx` return each other's answer
  ([querytest-py#80](https://github.com/joekirincic/querytest-py/issues/80)).

- Division by zero returns infinity. Databricks returns `NULL` or
  raises, depending on ANSI mode
  ([querytest-py#81](https://github.com/joekirincic/querytest-py/issues/81)).

- `unix_timestamp(ts)` on a timestamp column cannot run
  ([querytest-py#87](https://github.com/joekirincic/querytest-py/issues/87)).

- `date_format(d, 'yyyy-MM-dd')` reports a translation gap that is
  false, so it raises with `strict_translation = TRUE`
  ([querytest-py#88](https://github.com/joekirincic/querytest-py/issues/88)).

SQL Server (`"tsql"`):

- A `POSIXct` mock column is typed as `ROWVERSION` and comes back as raw
  bytes. Give its type with
  [`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md),
  as in
  `mocks = list("dbo.T" = mock_table(df, types = list(t = "DATETIME2")))`
  ([querytest-r#80](https://github.com/joekirincic/querytest-r/issues/80)).

- `AVG` of an integer column returns a fraction; SQL Server returns an
  integer
  ([querytest-py#82](https://github.com/joekirincic/querytest-py/issues/82)).

- `CAST(s AS varchar(3))` does not truncate, and
  `CONVERT(varchar(10), d, 120)` returns a full timestamp
  ([querytest-py#83](https://github.com/joekirincic/querytest-py/issues/83)).

- `CROSS APPLY` and `OUTER APPLY` cannot run
  ([querytest-py#84](https://github.com/joekirincic/querytest-py/issues/84)).

- `TOP ... WITH TIES`, `+` between strings and the `MONEY` type cannot
  run
  ([querytest-py#85](https://github.com/joekirincic/querytest-py/issues/85)).

- `SELECT ... INTO` is run, not refused
  ([querytest-py#86](https://github.com/joekirincic/querytest-py/issues/86)).

## What to do about it

- Turn on strict translation for the project, with
  `options(querytest.strict_translation = TRUE)`. A difference querytest
  knows of then fails the test instead of warning.

- Check a few results by hand when you start, against what your engine
  returns, for the functions your queries lean on.

- Run the queries that matter on your own engine too. Pass a
  `connection` to a test database: nothing is translated, and mocks
  still replace the tables.

- Report a difference you find. A wrong answer that passes silently is
  the kind of bug querytest most wants to hear about.

## Settings

A dialect name can carry settings after a comma, each written as
`setting = value` and separated by commas, as in
`"duckdb, normalization_strategy = case_sensitive"`. Two settings:

- `normalization_strategy`: how unquoted identifiers are compared, and
  so how a `mocks` key matches a table name: `lowercase`, `uppercase`,
  `case_sensitive`, `case_insensitive` or `case_insensitive_uppercase`.
  Each dialect has its own default (Postgres folds to lower case,
  Snowflake to upper case).

- `version`: the version of the database the SQL is written for, where
  the dialect's rules depend on it, such as `"postgres, version = 14"`.

An unknown setting is a `querytest_invalid_argument_error` too. A
dialect with settings is still that dialect:
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
does not translate `"duckdb, normalization_strategy = case_sensitive"`
to run it on DuckDB.

## See also

Other querytest API:
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md),
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md),
[`querytest_error`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md),
[`querytest_options`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md),
[`querytest_warning`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_warning.md),
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md),
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
