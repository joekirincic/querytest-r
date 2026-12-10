#' Dialect names and settings
#'
#' querytest reads your SQL in the dialect you name. Every function that takes
#' SQL takes that name as `source_dialect`, and [to_sql()] and
#' [translation_gaps()] take the name of a dialect to render in. A dialect is
#' named by a lower-case string such as `"postgres"`, `"bigquery"` or
#' `"snowflake"`, optionally followed by settings. querytest parses and
#' translates SQL with sqlglot, and the names and settings on this page are
#' sqlglot's.
#'
#' @section Dialect names:
#' With the version of sqlglot that querytest uses now, the names are:
#' `"athena"`, `"bigquery"`, `"clickhouse"`, `"databricks"`, `"dax"`,
#' `"doris"`, `"dremio"`, `"drill"`, `"druid"`, `"duckdb"`, `"dune"`,
#' `"exasol"`, `"fabric"`, `"hive"`, `"materialize"`, `"mysql"`, `"oracle"`,
#' `"postgres"`, `"presto"`, `"prql"`, `"redshift"`, `"risingwave"`,
#' `"singlestore"`, `"snowflake"`, `"solr"`, `"spark"`, `"spark2"`,
#' `"sqlite"`, `"starrocks"`, `"tableau"`, `"teradata"`, `"trino"` and
#' `"tsql"` (SQL Server). [querytest_sitrep()] shows the sqlglot version in
#' use.
#'
#' Name the dialect the SQL is written for, not the engine the test runs on:
#' a Postgres query is `"postgres"` even when it runs on DuckDB, and
#' [run_mocked()] translates it for the engine. Names are case-sensitive:
#' write `"postgres"`, not `"postgresql"` or `"Postgres"`, and `"tsql"` for
#' SQL Server. An unknown name is a `querytest_invalid_argument_error` that
#' suggests the nearest names, checked before anything is rewritten.
#'
#' @section Settings:
#' A dialect name can carry settings after a comma, each written as
#' `setting = value` and separated by commas, as in
#' `"duckdb, normalization_strategy = case_sensitive"`. Two settings:
#'
#' * `normalization_strategy`: how unquoted identifiers are compared, and so
#'   how a `mocks` key matches a table name: `lowercase`, `uppercase`,
#'   `case_sensitive`, `case_insensitive` or `case_insensitive_uppercase`.
#'   Each dialect has its own default (Postgres folds to lower case,
#'   Snowflake to upper case).
#' * `version`: the version of the database the SQL is written for, where the
#'   dialect's rules depend on it, such as `"postgres, version = 14"`.
#'
#' An unknown setting is a `querytest_invalid_argument_error` too. A dialect
#' with settings is still that dialect: [run_mocked()] does not translate
#' `"duckdb, normalization_strategy = case_sensitive"` to run it on DuckDB.
#'
#' @name dialects
#' @family querytest API
NULL
