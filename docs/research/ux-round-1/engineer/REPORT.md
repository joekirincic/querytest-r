# querytest 0.0.0.9000: evaluation from a senior data engineer

> Simulated user study, round 1 (2026-11-25). Written by an agent role-playing a
> senior data engineer who had never seen the package, working only from the
> installed help pages and vignettes of the `poc` branch at `c4a76f9`. The
> scripts behind every claim are `NN_*.R` here, with output in `NN_*.out`, and
> a small testthat suite is in `suite/` where present.

Setup: R 4.6.0, querytest 0.0.0.9000. The default connection is DuckDB, which loads extensions from `.../duckdb/extensions/v1.5.2/...`.

## First impression

*Opinion.* This is the right idea, built by someone who has been burned. Rewriting table references into CTEs is the correct hermetic primitive. Keeping `render_mocked()`, `run_mocked()` and `analyze()` separate keeps the design honest about what it does. The vignettes are unusually candid about the traps (`1` is a double, unused mocks silently read real tables, integer division). I had a first test passing within minutes.

Then I pointed it at what I actually maintain: schema-qualified tables, money in DECIMAL, BIGINT keys, a few thousand fixture rows, a snapshot of the rendered SQL. Several failures were silent: money got rounded, a duplicate mock key was dropped, a multi-statement script went through unrewritten. Rendering is also quadratic in fixture size. I review dependencies the way I review PRs, and today this one gets "request changes". The core is sound and most of the fixes are tractable.

## What I liked

- **The three verbs are cleanly separated.**
  - `render_mocked()` gives the exact SQL that will run.
  - `run_mocked()` is documented as render plus `DBI::dbGetQuery()`, so nothing is hidden.
  - `analyze()` reports what matched without rendering.
- **`analyze()` returns a plain R list with no Python objects** (`mocked`, `passthrough`, `unused_mocks`, `cte_names`, `inputs`). I can assert on it and save it with `saveRDS()`. Its print method puts unused mocks first, which is the right priority.
- **`select_cte` lets me test a six-CTE dbt model one step at a time.** `select_cte = "latest"` returned exactly the deduplicated rows. This is the feature I'd sell to the team.
- **Postgres-to-DuckDB translation shows real care for semantics.**
  - Integer division on integer mocks became `amt // id`.
  - `ROW_NUMBER() ... ORDER BY updated_at DESC` became `DESC NULLS FIRST`, which keeps Postgres's NULL ordering.
  - These all translated and ran correctly (`11_followups.out`):
    - Postgres: `DISTINCT ON`, `::`, `string_agg(... ORDER BY)`, `to_char`, `generate_series`.
    - Redshift: `DATEADD`, `NVL`, `LISTAGG ... WITHIN GROUP`.
    - BigQuery: `QUALIFY`, `SAFE_DIVIDE`, `DATE_TRUNC(d, MONTH)`, `UNNEST`, `/` vs `DIV`.
- **Errors from querytest's own checks are good.**
  - They are classed, all inheriting from `querytest_error`.
  - Some carry useful fields, such as `querytest_passthrough_error$passthrough = "raw.orders"`.
  - R-side messages are specific and actionable. Examples:
    - "Mock `orders` has zero rows, so its schema must name exactly its columns. Missing from schema: `amt`."
    - The NaN message: "...Add a schema entry for this column, e.g. `schemas = list(t = c(x = "DOUBLE"))`."
- **Hermetic by default.** Each call gets a fresh DuckDB. Runs against my own connection created no temp tables: `information_schema.tables` was unchanged.
- **Deterministic for identical inputs.** Re-rendering, reordering the `mocks` list, or passing a tibble instead of a data.frame all gave byte-identical SQL.
- **Escaping and empty tables are handled correctly.**
  - `O'Brien`, unicode, embedded newlines, backslashes and `""` all round-tripped.
  - A zero-row mock renders as `SELECT CAST(NULL AS TIMESTAMP) AS updated_at WHERE FALSE`, which is exactly what an incremental first-run test needs.
- **Broad type-name coverage in `schemas`.** It accepted `text`, `double precision`, `float8`, `int8`, `INT64`, `BIGNUMERIC`, `timestamp with time zone` and `SUPER`.
- **CI behaviour without Python is clean.** `querytest_available()` returns FALSE and never errors, and calls raise `querytest_not_installed_error`. The vignette's `REQUIRE_QUERYTEST=true` pattern is exactly the advice I'd give.
- **It accepts `DBI::SQL()`, `glue::glue_sql()` and `readLines()` output as `sql`.**
- **Low per-call overhead for small fixtures.** The first call took about 1.1 s (Python start-up). After that, 20 small calls took 0.24 s in total.

## What concerns me (ranked by severity)

### 1. Render time is quadratic in mock rows. **design** (blocker)

`14_scaling.R` renders a three-column mock with `SELECT COUNT(*) FROM t`:

```
n=  250 render=0.40s  exec_rendered_in_duckdb=0.01s chars=12854
n=  500 render=1.49s  exec_rendered_in_duckdb=0.01s chars=25735
n= 1000 render=6.45s  exec_rendered_in_duckdb=0.02s chars=51672
n= 2000 render=25.99s exec_rendered_in_duckdb=0.05s chars=104266
n= 3000 render=60.27s exec_rendered_in_duckdb=0.08s chars=157019
```

- Doubling the rows quadruples the time, while the database runs the result in under 0.1 s.
- On the realistic model, 1,500 mock rows took 18.8 s to render (`13_perf.partial.out`). `dbWriteTable` plus the original SQL took 0.03 s and gave identical results.
- The 5,000-row run had not finished after 10 minutes, so I stopped it.

Why it matters: a few hundred tests with realistic fixtures would take hours, and rendered SQL in the hundreds of KB can't be reviewed.

What I'd want: linear rendering (for example, one `VALUES` list instead of N `UNION ALL SELECT`s). For large fixtures, an opt-in materialisation path such as `duckdb_register()`.

### 2. `DECIMAL` schemas silently lose scale, and parameterised types are rejected. **bug** (blocker for money)

```r
schemas = list(t = c(x = "DECIMAL(18,2)"))
#> querytest_invalid_schemas_error: ...has parameterized type `DECIMAL(18,2)`. querytest schemas take base types only; use `DECIMAL`.
fx <- data.frame(rate = c(1.2345, 0.0001), amt = c(100L, 100L))
run_mocked("SELECT rate, amt * rate AS converted FROM fx", list(fx = fx), "postgres", schemas = list(fx = c(rate = "DECIMAL")))
#>    rate converted
#> 1 1.235     123.5
#> 2 0.000       0.0
```

- The error message steers you into `CAST(... AS DECIMAL)`, which on DuckDB is `DECIMAL(18,3)`. An FX rate of 0.0001 becomes 0.
- Without a schema the values are correct, so adding the type pin *introduces* the bug.
- `NUMERIC(38,9)` and `VARCHAR(10)` are also rejected.
- The array error contradicts itself: "has parameterized type `INT[]`... use `INT[]`."

What I'd want: accept full type expressions and render them verbatim.

### 3. Mock column aliases aren't quoted. **bug**

```r
render_mocked('SELECT "OrderId" FROM t', list(t = data.frame(OrderId = 1L, `select` = 2L, `1abc` = 3L, check.names = FALSE)), "postgres")
#> WITH __qt_mock__t AS (SELECT 1 AS OrderId, 2 AS select, 3 AS "1abc") SELECT "OrderId" FROM __qt_mock__t
run_mocked('SELECT "OrderId", "order id" FROM t', list(t = data.frame(OrderId=1L, `order id`=2L, check.names=FALSE)), "postgres")
#> Parser Error: syntax error at or near "id"  LINE 1: ...(SELECT 1 AS OrderId, 2 AS order id) ...
```

- On a real Postgres, `1 AS OrderId` folds to `orderid`, so `"OrderId"` wouldn't resolve. Snowflake has the same problem.
- DuckDB is case-insensitive, so these tests pass locally and fail against a real `con`.

### 4. Inputs are silently dropped or mangled, even with `strict = TRUE`. **bug**

```r
run_mocked("SELECT * FROM orders", list(orders = data.frame(a=1L), ORDERS = data.frame(a=2L)), "postgres", strict = TRUE)
#>   a
#> 1 2                                   # second key silently wins
run_mocked("SELECT id FROM orders", m, "postgres", schemas = list(ordrs = c(id = "INT")), strict = TRUE)   # schema-key typo ignored
analyze("SELECT * FROM raw.orders", list(`raw orders` = df), "postgres")          #> ! unused mocks: raw
analyze("SELECT * FROM raw.orders", list(`raw.orders.extra.x` = df), "postgres")  #> ! unused mocks: raw.orders.x
analyze("SELECT * FROM raw.orders", list(`raw.` = df), "postgres")                #> querytest_parse_error ... "SELECT * FROM raw."  (SQL I never wrote)
render_mocked("SELECT * FROM raw.orders JOIN raw__orders USING (customer_id)", list(`raw.orders`=a, raw__orders=b), "postgres")
#> WITH __qt_mock__raw__orders AS (...), __qt_mock__raw__orders AS (...)   -> DuckDB "Duplicate CTE name", unclassed
```

- Mock keys appear to be parsed as SQL, so the "unused mocks" line reports names the user never typed.
- At team scale, shared fixture lists get merged and renamed. Each of these failures produces a test that silently tests the wrong thing.

### 5. Multi-statement SQL silently passes through unrewritten. **bug**

```r
cat(render_mocked("SELECT 1 FROM orders; SELECT 2 FROM orders", m, "postgres"))
#> SELECT 1 FROM orders; SELECT 2 FROM orders
analyze(...)  #> ! unused mocks: orders   mocked: (none)   passthrough: (none)
```

- The plan claims the query reads no tables at all.
- Against a real `con` this would silently run on real data.
- I'd want either every statement rewritten or a classed error.

### 6. NaN/Inf with a schema renders invalid SQL. **bug**

```r
run_mocked("SELECT x FROM t", list(t = data.frame(x = c(NaN, Inf, -Inf))), "duckdb", schemas = list(t = c(x = "DOUBLE")))
#> Binder Error: Referenced column "nan" was not found ...  WITH __qt_mock__t AS (SELECT CAST(nan AS DOUBLE) AS x UNION ALL SELECT CAST(inf AS DOUBLE) ...
```

- The same happens for postgres and bigquery targets and for `FLOAT`.
- This is exactly the fix the NaN error message recommends.

### 7. Execution-time failures come back as raw DuckDB errors on one very long line. **design**

- When the database rejects the query, you get an unclassed `rlang_error` from `dbSendQuery(conn, statement, ...)`.
- It carries no querytest context and no `$sql`, and the `LINE 1:` caret points into one huge line. For example, a mock missing a column the model uses:

  ```
  Error in `dbSendQuery(conn, statement, ...)`: Binder Error: Values list "o" does not have a column named "currency"
  LINE 1: ...rent), src AS (SELECT o.order_id, o.customer_id, o.amount, o.currency, ...
  ```
- `AT TIME ZONE` (needs DuckDB's ICU extension) and `CAST AS JSON` fail with "Extension Autoloading Error" when extensions can't be downloaded, which is typical of locked-down CI.
- Fixture drift is the most common failure in a real suite, and this is the failure mode the package helps least with.

What I'd want: a `querytest_execution_error` carrying `$sql` and `$parent`, plus a hint such as "mock `raw.orders` has no column `currency`".

### 8. sqlglot warnings bypass R entirely, and some semantic differences go unreported. **design**

From `12_warn.R` (`EXTRACT(epoch FROM TIMESTAMPTZ '...')`, postgres to duckdb):

```
stdout: gaps: character(0) ; R warnings: 0 ; R messages: 0 ; strict_translation=TRUE does not error
stderr: EXTRACT from TIMESTAMPTZ / TIMESTAMPLTZ may produce different results due to timezone handling differences  (x4)
```

- These warnings can't be suppressed or tested from R, and they never reach `translation_gaps()`.
- Division by zero errors in Postgres but returns `NA` on DuckDB, and no gap is reported.
- `strict_translation` reads like a guarantee but appears to cover only integer division.

### 9. Types are inferred from R values rather than declared from the warehouse contract. **design**

- Doubles without a schema become decimal literals:
  - An id of `3000000000.0` becomes `DECIMAL(11,1)`.
  - `CAST(customer_id AS VARCHAR)` then returns `"3000000001.0"` and `"7.0"`, where production gives `"3000000001"`.
  - Surrogate-key and hash tests would pass hermetically and differ in production.
- Postgres integer columns mocked with R doubles turn `amt / id` into `5.0, 3.5` instead of `5, 3`, and no gap is reported.
- There is no validation: `1.7` with an `INT` schema silently becomes `2`, and `'x'` with an `INT` schema fails with a raw DuckDB conversion error.
- No exported helper derives schemas from a connection.

### 10. Schema-qualified and quoted table names are undocumented. **docs / friction**

- None of the docs show `raw.orders`. My first attempt failed with `strict mode: mock keys that matched no table: dim_customer, orders`, with no "did you mean `raw.orders`?".
- BigQuery tables need the full `my-proj.raw.orders` key.
- A quoted `"Raw"."Orders"` needs the key `'"Raw"."Orders"'`; `Raw.Orders` normalises to `raw.orders` and doesn't match.
- The help text's "`"Orders"` matches `orders` in Postgres" reads like a SQL quoted identifier but means the R string, which is misleading.

### 11. Rendered SQL depends on the machine time zone. **bug / friction**

`09_tzdet.out`, using `as.POSIXct("2024-03-10 06:00:00")` with a `TIMESTAMP` schema:

```
TZ=UTC                  CAST('2024-03-10 06:00:00+00:00' AS TIMESTAMP)
TZ=America/Los_Angeles  CAST('2024-03-10 06:00:00-07:00' AS TIMESTAMP)
TZ=Asia/Kolkata         CAST('2024-03-10 06:00:00+05:30' AS TIMESTAMP)
```

- The query results are the same, but the text isn't, so snapshots recorded on a New York laptop fail in UTC CI.
- With a `TIMESTAMP` schema, a New York POSIXct comes back as the same wall clock labelled UTC, so `out$ts == input$ts` is FALSE. This needs to be documented.

### 12. The default connection can't be configured. **design**

- BIGINT values come back as doubles: `CAST('9007199254740993' AS BIGINT)` returns `9007199254740992`.
- `COUNT(*)` comes back as numeric, whereas RPostgres gives integer64.
- There's no hook to `LOAD icu` or set the time zone.
- My own `duckdb(bigint = "integer64")` connection fixes the output side, but `integer64` mock columns are rejected (`querytest_unsupported_column_error`).

### 13. Error messages are inconsistent. **friction**

- An unknown dialect ("postgresql") raises `querytest_python_error`, which `?querytest_error` says "usually means a bug in querytest". The message itself is good: "Did you mean postgres?"
- The Date error doesn't name the table or column, and it leaks a Python repr: "cannot render value datetime.date(2024, 1, 1)... Provide a schema entry for this column."
- Python-side messages use internal names such as "mock table '__qt_mock__orders' ...".
- `con = "duckdb"` produces a raw S4 dispatch error instead of `querytest_invalid_argument_error`.

### 14. Rendered SQL is a single line, so snapshots are unreviewable. **friction**

- Changing one mock value (`12.25` to `12.26`) produces a one-line diff of roughly 1,800 characters.
- `--` comments are moved to the front as `/* */`.
- There's no `pretty` argument.

### 15. `strict = FALSE` is the default. **design**

- The vignette says "Always pass `strict = TRUE`".
- I reproduced a typo key (`raw.order`) silently reading the real table, which returned `amt = 1000`.
- Prefer strict by default, or at least `options(querytest.strict = TRUE)`.

### 16. The parser accepts SQL in the wrong dialect. **docs / friction**

- `id::text` ran under bigquery, `ILIKE` under tsql, and `CAST AS VARCHAR` under bigquery.
- The vignette acknowledges this. A project-level `source_dialect` option would reduce copy-paste mistakes.

### 17. CI needs Python 3.14.3 or later, with no Python-free path. **design (CI)**

- Our R CI images would need a brand-new Python. Without it every querytest test skips, and the docs themselves note that an all-skipped suite still passes.

## Type-fidelity table

`source_dialect = "postgres"`, run on the default DuckDB. ⚠ marks a surprise.

| R input | schemas | Literal in rewritten SQL | DuckDB type | Back in R | Notes |
|---|---|---|---|---|---|
| `c(1L, NA, .Machine$integer.max)` | – | `1`, `NULL`, `2147483647` | INTEGER | integer, identical | ✓ |
| `c(1, 2)` | – | `1.0`, `2.0` | DECIMAL(2,1) | numeric | Documented; not DOUBLE |
| `c(0.1+0.2, 1/3)` | – | `0.30000000000000004`, `0.3333333333333333` | DECIMAL(18,17) | `1/3` returns `0.33333333333333326` | ⚠ not bit-identical |
| `c(1e20, 1e-20)` | – | `1e+20`, `1e-20` | DOUBLE | identical | ⚠ type flips by magnitude |
| `c(10.5, 12.25, 99.99)` | – | as written | DECIMAL(4,2) | numeric | ✓ |
| `c(0.1, 1/3)` | DOUBLE | `CAST(0.1 AS DOUBLE)` | DOUBLE | identical | ✓ |
| `c(1.2345, 0.0001)` | DECIMAL / NUMERIC | `CAST(1.2345 AS DECIMAL)` | DECIMAL(18,3) | `1.235`, `0.000` | ⚠⚠ silent rounding |
| any | `DECIMAL(18,2)`, `NUMERIC(38,9)`, `VARCHAR(10)`, `INT[]` | – | – | invalid_schemas_error | ⚠ |
| `3000000000` (double id) | – | `3000000000.0` | DECIMAL(11,1) | numeric; VARCHAR cast gives `"3000000001.0"` | ⚠ |
| `9007199254740993` (double) | BIGINT | `CAST(9007199254740992.0 AS BIGINT)` | BIGINT | `9007199254740992` | Lost in R already |
| `"9007199254740993"` | BIGINT | `CAST('9007199254740993' AS BIGINT)` | BIGINT | `9007199254740992` (num) | ⚠ default con; exact with own integer64 con |
| integer64 | any | – | – | unsupported_column_error | ⚠ |
| `c(1L, 2L)` | BIGINT | `CAST(1 AS BIGINT)` | BIGINT | numeric | ⚠ class changes |
| `1.7` | INT | `CAST(1.7 AS INT)` | INTEGER | `2L` | ⚠ silent |
| `c("12", "x")` | INT | `CAST('x' AS INT)` | – | raw Conversion Error | ⚠ unclassed |
| `c(TRUE, FALSE, NA)` | – | `TRUE`, `FALSE`, `NULL` | BOOLEAN | identical | ✓ |
| `TRUE` | VARCHAR | `CAST(TRUE AS TEXT)` | VARCHAR | `"true"` | Matches PG |
| `c(NA, NA)` | – / INT | – / `CAST(NULL AS INT)` | – / INTEGER | missing_schema_error / int NA | ✓ |
| `c("a", NA)`, factor | – | `'a'`, `NULL` | VARCHAR | character | ✓ (factor documented) |
| Date | – | – | – | ambiguous_type_error | ⚠ no column named |
| Date | DATE | `CAST('2024-02-29' AS DATE)` | DATE | identical | ✓ |
| POSIXct UTC `.123456` | TIMESTAMP | `'...06:00:00.123456+00:00'` | TIMESTAMP | identical | ✓ microseconds |
| POSIXct NY 06:00 | TIMESTAMP | `'...-04:00'` | TIMESTAMP | 06:00 **UTC** | ⚠ tz relabelled |
| POSIXct NY 06:00 | TIMESTAMPTZ | `'...-04:00'` | TIMESTAMPTZ | 10:00 UTC | ✓ same instant |
| POSIXct DST fall-back ×2 | TIMESTAMPTZ | `-04:00` then `-05:00` | TIMESTAMPTZ | 05:30, 06:30 UTC | ✓ |
| POSIXct without `tz=` | any | offset from machine TZ | – | – | ⚠ SQL text not reproducible |
| NaN/Inf | – / DOUBLE | – / `CAST(nan AS DOUBLE)` | – | good error / Binder Error | ⚠⚠ |
| `"12:34:56"`, `"1 day"` | TIME, INTERVAL | casts | TIME, INTERVAL | difftime | Driver |
| UUID string | UUID | cast | UUID | identical | ✓ |
| JSON string | JSON | cast | – | extension autoload error | ⚠ offline |
| difftime, list, blob | – | – | – | unsupported_column_error | ✓ clear |
| zero-row data frame | full schema | `... WHERE FALSE` | declared types | 0 rows | ✓ |
| `COUNT(*)`, `SUM(int)` | – | – | BIGINT, HUGEINT | numeric | ⚠ RPostgres gives integer64 |

## Wishlist

1. Full type expressions in `schemas`, plus schemas read from a connection: `schemas = qt_schemas_from(con, c("raw.orders", "analytics.dim_customer"))`.
2. A fixture object bundling rows, types and table name: `qt_mock("raw.orders", rows = fx_orders(), types = c(amount = "NUMERIC(18,2)", updated_at = "TIMESTAMPTZ"))`, then `run_mocked(sql, list(orders, dim), "postgres")`.
3. Linear rendering, plus `materialize = "auto"` (VALUES below N rows, `duckdb_register()` above).
4. `render_mocked(..., pretty = TRUE)` for snapshots.
5. `querytest_execution_error` carrying `$sql` and `$parent`.
6. Project-level options: `options(querytest.strict = TRUE, querytest.source_dialect = "postgres", querytest.con = function() DBI::dbConnect(duckdb::duckdb(bigint = "integer64")))`.
7. testthat helpers such as `expect_query_rows(sql, mocks, expected = tibble(...), ignore_order = TRUE)` that print the rendered SQL and a row diff on failure.
8. Accept dbplyr `tbl_lazy` objects and `DBI::Id()` keys directly.
9. "Did you mean `raw.orders`?" for unused mocks.
10. sqlglot warnings raised as classed R warnings, included in `translation_gaps()` and enforced by `strict_translation`.
11. Native integer64 and hms mock columns.
12. A Python-free CI mode: `run_mocked(..., cache = test_path("_rendered"))` replays committed SQL when the input hash matches.
13. Render POSIXct in UTC, so the SQL text doesn't depend on the machine time zone.

## Verdict

*Opinion:* **not approved as a team dependency today**, though fine for a pilot on a few pure-SELECT models with small integer and string fixtures.

**Blockers:**
- Quadratic render time (concern 1).
- DECIMAL precision loss and no `DECIMAL(p,s)` (2).
- Unquoted mock column aliases (3).
- Silent drops and mangling: colliding keys, schema-key typos, key parsing, CTE-name collision, multi-statement passthrough (4, 5).
- NaN/Inf producing invalid SQL (6).

My bar for a test tool is that it never lies silently.

**What would make me an advocate:**
- Fix the blockers.
- Wrap execution errors with the SQL attached (7).
- Add `pretty = TRUE` (14).
- Make strict-by-default available as a project option (15).
- Let me declare or import warehouse schemas once (wishlist 1–2).

With those, `select_cte` plus `analyze()` would replace our scratch-schema-in-dev-warehouse approach for most model tests. The design instincts are already right: explicit dialects, rewrite separated from execution, classed errors, no hidden state. What's left is mostly finishing work, not rethinking.
