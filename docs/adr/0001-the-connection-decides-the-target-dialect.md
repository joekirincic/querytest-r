# 1. The connection decides the target dialect

Date: 2026-12-09

Status: accepted

## Context

`run_mocked()` and `render_mocked()` took a `target_dialect` argument, as
their Python counterparts did. In `run_mocked()` it defaulted to DuckDB with
no connection and to `source_dialect` with one, and a DuckDB connection with
a non-DuckDB source and no target was an error
(`querytest_dialect_mismatch_error`). Callers had to name a dialect that the
database they were about to run on already implied, and `render_mocked()`
doubled as a transpiler, which is not its job.

## Decision

`target_dialect` is removed from `run_mocked()` and `render_mocked()`, with
no deprecation period (the package is not on CRAN).

- **The connection decides the target.** `run_mocked()` renders for DuckDB
  with `con = NULL` or a DuckDB connection, for SQLite with an RSQLite
  connection, and in `source_dialect`, untranslated, with any other
  connection. A source that already is the engine's dialect, settings
  included (`"duckdb, normalization_strategy = case_sensitive"`), is rendered
  as written.
- **Only DuckDB and SQLite are detected**, because their drivers each reach
  exactly one engine. A driver otherwise names a wire protocol, not a
  dialect: RPostgres reaches Postgres and Redshift, odbc reaches anything.
  Inferring from those could translate a query into the wrong dialect
  without a word, which is worse than not translating.
- **`render_mocked()` does not translate.** It renders the rewritten query
  in `source_dialect`. A same-dialect render has no translation gaps, so its
  `strict_translation` argument went too. `strict_translation` and the
  translation warning stay on `run_mocked()`, for whatever target the rule
  picks.
- **One explicit place to ask for another dialect:** `to_sql(plan,
  target_dialect)` and `translation_gaps(plan, target_dialect)`, the
  counterparts of Python's `RewritePlan.to_sql` and
  `RewritePlan.translation_gaps`. The DuckDB SQL that `run_mocked()` runs is
  `to_sql(analyze(sql, mocks, source_dialect), "duckdb")`.
- **The R and Python public APIs should be identical.** querytest-py makes
  the same change at the same time; the remaining differences are tracked,
  not designed in.

## Consequences

- `querytest_dialect_mismatch_error` has no case left to raise and is gone:
  a DuckDB connection with a non-DuckDB source translates.
- A query run on a Postgres, Redshift, Snowflake or ODBC connection must be
  written in that database's dialect, with `source_dialect` set to it.
- Supporting another engine means adding a connection class whose engine is
  certain, not a guess from its driver.
