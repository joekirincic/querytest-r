# querytest: usability report from a data analyst

> Simulated user study, round 1 (2026-11-25). Written by an agent role-playing an
> e-commerce data analyst who had never seen the package, working only from
> the installed help pages and vignettes of the `poc` branch at `c4a76f9`. The
> scripts behind every claim are `NN_*.R` here, with output in `NN_*.out`.
> Timings were taken while another R process was also running.

Persona: e-commerce data analyst. I write Postgres and Snowflake SQL (revenue, cohorts, funnels, window functions) and work in RStudio with the tidyverse. I am not a software engineer.

## First impression

This is the first "test your SQL" tool I've seen that doesn't make me spin up a database or write fixtures into temp tables. I read the getting-started vignette for about five minutes, pasted a tribble, and got a correct result on the first try (`02_first.out`, 0.8 s cold). My Snowflake query with `QUALIFY`, `IFF`, `DATEDIFF` and `DIV0` ran unchanged against a few rows, which was a real "oh nice" moment. `select_cte` is exactly what I want when a six-CTE query is wrong.

Then I hit dates. Every real metric query I write has a date or timestamp in it, and each one costs me a round trip through an error that reads like Python (`datetime.date(2024, 1, 20)`) and doesn't say which table or column it means. Timestamps also quietly shift by my UTC offset. That's exactly the kind of bug I came here to catch, so it shook my trust. It's promising and clever, but it doesn't yet feel built for people whose data is mostly dates.

## What I loved

1. **One call, zero setup.** `run_mocked(sql, list(orders = orders), "postgres")` worked with a tribble. No connection, no `CREATE TABLE`, no cleanup. The second call took 0.016 s.
2. **Dialect translation handled my real SQL.** All of these ran and gave the right numbers (`05_retention.out`, `12_numeric.out`):
   - Postgres: `DATE_TRUNC('week', …)::date`, `INTERVAL '8 days'`, `COUNT(DISTINCT CASE …)`, `COUNT(*) FILTER (WHERE …)`, `ROW_NUMBER() OVER`.
   - Snowflake: `QUALIFY`, `IFF`, `DATEDIFF('day', …)`, `DIV0`, reusing a column alias later in the same SELECT, and 3-part table names.
3. **It caught my planted fan-out bug.** In a funnel, `LEFT JOIN cart_adds` duplicated purchase rows, so `paid_search` revenue came out 80 instead of 40. `expect_equal(out$revenue, c(NA, 40))` failed with `[2] 80 - 40 == 40` (`06_funnel_fanout.out`). This is the reason I'd use the package.
4. **`select_cte` lets me check one CTE at a time.** A typo gives `no top-level CTE named 'per_customer'; available: per_cust, ranked`, which is a great error.
5. **`render_mocked()` gives me SQL I can share.** I get a self-contained string I could paste into a Snowflake worksheet or show a colleague.
6. **Postgres integer division is preserved.** `SUM(int)/COUNT(*)` gave `11`, and `7 / 2` gave `3`.
7. **The R-side error messages are excellent.** Some examples:
   - Passing a data frame instead of a list: `` `mocks` must be a named list of data frames, not an object of class `tbl_df`, `tbl`, `data.frame`. Wrap it: `list(<table name> = df)`. ``
   - A misspelled type: `` Did you mean `TIMESTAMP`? ``
   - A `difftime` or list column gets a clear "convert it first" message.
   - The `NaN`/`Inf` message names the table and column and shows the exact `schemas =` to write.
8. **The `analyze()` printout explained a failed mock.** `! unused mocks: orders … passthrough: analytics.orders` is how I worked out why my schema-qualified mock didn't apply.
9. **Awkward values just worked.** Quotes, `50" TV`, emoji and backslashes in strings, factors, `NA` becoming `NULL`, logical columns, and `0.1 + 0.2 == 0.3`.

## What frustrated me (most painful first)

### 1. Date and timestamp columns need a schema, and the errors are unhelpful (friction + docs)

R already knows a `Date` column is a date, but I still have to declare it, even for a column the query never reads. With two tables I needed three failed runs to find every missing schema (`17_dates_one_at_a_time.out`):

```
cannot render value datetime.date(2024, 1, 1) of type date as a SQL literal without a schema. Provide a schema entry for this column.
cannot render value datetime.datetime(2026, 11, 25, 17, 31, 38, 587743, tzinfo=datetime.timezone(datetime.timedelta(days=-1, seconds=68400))) of type datetime as a SQL literal without a schema. ...
cannot render value datetime.date(2024, 1, 2) of type date ...
```

"This column" never names a column, and the second error was for `last_login`, which the query doesn't use. A schema whose table key is mistyped (`schemas = list(evv = …)`) is silently ignored, and you get the same error again (`04b_timezones.out`).

What I wanted:
- `Date` becomes `DATE` and `POSIXct` becomes `TIMESTAMP` automatically.
- Failing that, one error listing every column as `table.column`, with a copy-pasteable `schemas = list(...)`, the way the `NaN` message already does.
- An error when a schema key matches no mock.

### 2. POSIXct timestamps silently shift by my UTC offset (bug, or at least undocumented)

My laptop is in America/New_York. Here is what happened (`04_timezones.out`, `04b_timezones.out`):

```r
orders <- tibble(order_id = 1:2,
  created_at = as.POSIXct(c("2024-01-31 23:30:00","2024-02-01 00:30:00"), tz = "America/New_York"))
out <- run_mocked("SELECT * FROM orders", list(orders = orders), "postgres",
                  schemas = list(orders = c(created_at = "TIMESTAMP")))
format(out$created_at, tz = "UTC", usetz = TRUE)
#> [1] "2024-01-31 23:30:00 UTC" "2024-02-01 00:30:00 UTC"
format(orders$created_at, tz = "UTC", usetz = TRUE)
#> [1] "2024-02-01 04:30:00 UTC" "2024-02-01 05:30:00 UTC"
all.equal(out$created_at, orders$created_at)
#> [2] "Mean absolute difference: 18000"
```

- The rendered SQL is `CAST('2024-01-31 23:30:00-05:00' AS TIMESTAMP)`. The offset is written into the SQL and then thrown away.
- So a timestamp comparison in a test fails, and "which month does an 11:30pm order land in" depends on my laptop's timezone.
- When I tried `TIMESTAMPTZ`, DuckDB failed: `Extension Autoloading Error … "icu" … Install it first using "INSTALL icu"`. That is probably specific to this offline sandbox, but it was still a dead end for me.

What I wanted: a documented rule (for example, convert to UTC), or a `tz =` argument, or at least a warning. A vignette section on timestamps and time zones would help too.

### 3. Mocks get very slow past a few hundred rows (bug: performance)

From `16_scaling.out` (another R process was running at the same time, so treat these as rough):

| Mock rows | `run_mocked()` time |
|---|---|
| 100 | 0.17 s |
| 500 | 1.55 s |
| 1,000 | 6.48 s |
| 2,000 | 26.44 s |

Time roughly quadruples each time the row count doubles. A 5,000-row mock ran for more than 2 minutes at 100% CPU before I killed it. I often paste a sample of real data as a mock, and nothing in the docs warns about this.

### 4. Schema-qualified and quoted table names don't match the way I'd expect, and the docs say nothing (friction + bug + docs)

From `08_names.out` and `09_quoted.out`:

- **Schema-qualified names.** `FROM analytics.orders` with `list(orders = …)` fails with ``The query reads table(s) with no mock: `analytics.orders` ``. The error never connects that table to the unused key `orders` I passed. `list(analytics.orders = …)` works once you guess it. Snowflake needs the full `prod_db.analytics.orders`.
- **Quoted Postgres names.** For `FROM "Orders"`, neither `list(orders = …)` nor `list(Orders = …)` matches. Only a key that includes the literal quotes, ``list(`"Orders"` = …)``, works. Meanwhile `analyze()` shows the table as `Orders`, without quotes.

What I wanted: a "did you mean `analytics.orders`?" hint, or a bare table name matching when it's unambiguous, plus a docs section on qualified and quoted names.

### 5. Known translation problems are silent by default (bug: unsafe default)

This Postgres query divides two integers, but one comes from a real table on my connection rather than a mock:

```r
run_mocked("SELECT o.customer_id, SUM(o.amount) / MAX(t.goal) AS pct FROM orders o JOIN targets t USING (customer_id) GROUP BY 1 ORDER BY 1",
           list(orders = orders), "postgres", target_dialect = "duckdb", con = con)
#> 1           1 4.285714     # Postgres would return 4
```

There was no warning. With `strict_translation = TRUE` the package does say `integer division not provably faithful: SUM(o.amount) / MAX(t.goal)`. So it knows the answer may differ from Postgres and stays quiet by default (`15_misc.out`). It should warn by default.

### 6. Multi-statement SQL is silently left unmocked (bug)

- `render_mocked("SELECT COUNT(*) AS n FROM orders; SELECT 2 AS y", list(orders = orders), "postgres")` returns the input unchanged.
- `analyze()` on the same kind of input reports `mocked: (none) passthrough: (none)`.
- `run_mocked("SELECT 1 AS x; SELECT 2 AS y;", list(), "postgres")` silently returns `y = 2`.
- A `CREATE TEMP TABLE …; SELECT …` script ends in a raw DuckDB error, "Table with name orders does not exist".

A single statement with a trailing `;` works fine. I'd want a clear "querytest handles one statement; found 2".

### 7. `strict = TRUE` is "always pass this", yet it's off by default (friction)

The testing vignette says "**Always pass `strict = TRUE`.**" If it's always right, it should be the default. As it is, the first time I forget it, a typo silently tests the real table.

### 8. DuckDB errors come through raw (friction)

A column typo, or Snowflake SQL labelled `"postgres"`, produces a long DuckDB error (`07_mistakes.out`). For example: `Catalog Error: Scalar Function with name iff does not exist!` followed by the rewritten SQL with `__qt_mock__orders` in it.

- The error is classed only `rlang_error`, not `querytest_error`, so the documented "catch every querytest error" pattern misses it.
- There's no hint that `source_dialect` might be wrong.
- Internal names also leak into querytest's own messages: `mock table '__qt_mock__finance__refunds' has zero rows`, and `rows have columns ['id', 'ts']` in Python list syntax.

### 9. Error class names read backwards, and a typo'd dialect is reported as a bug (docs/friction)

- `querytest_unmocked_table_error` is raised for an *unused mock* (a mock that matched no table).
- `querytest_passthrough_error` is raised for a table that is *not mocked*.
- I got these two mixed up when writing `expect_error(class = …)`.

For dialects:
- `"postgresql"` is reported as `querytest_python_error` ("Python raised ValueError: Unknown dialect 'postgresql'. Did you mean postgres?"). The help page says that class "usually means a bug in querytest". It should be an invalid-argument error.
- `"pg"` and `"sqlserver"` get no suggestion at all.
- The docs never list the valid dialect names.

### 10. Smaller papercuts (friction)

- **Tibble in, `data.frame` out.** `expect_equal(out, my_tibble)` fails on class alone, so I need `as_tibble(out)` everywhere (`10_testthat.out`).
- **A typed zero-row tibble still needs a schema naming every column.** A partial schema fails with ``Missing from schema: `order_id` `` (`11_compare.out`).
- **`"NUMERIC(10,2)"` is rejected** ("take base types only; use NUMERIC"), and that's exactly how I'd copy types from `information_schema`.
- **`COUNT(*)` comes back as a double**, not an integer.
- **SQL generated by `dbplyr::simulate_postgres()` failed to parse.** It came out with backtick quoting. That may be dbplyr's fault rather than querytest's.
- **No bind parameters.** `WHERE x > $1` fails with DBI's `Need to call dbBind() before dbFetch()`.

## Wishlist

```r
# Dates and timestamps just work, and stay the same instant
run_mocked(sql, list(events = tibble(ts = Sys.time(), d = Sys.Date())), "postgres")

# Set my dialect once per project
options(querytest.dialect = "snowflake")
run_mocked(sql, mocks)

# Freeze "now" so last-7-days queries are testable
run_mocked(sql, mocks, now = as.POSIXct("2024-03-10", tz = "UTC"))

# A testthat expectation built for result sets
expect_query_result(sql, mocks,
  expected = tribble(~month, ~net_revenue, as.Date("2024-01-01"), 110),
  ignore_row_order = TRUE)   # also ignore int vs double, data.frame vs tibble

# Mock by bare table name when unambiguous
run_mocked("SELECT * FROM PROD_DB.ANALYTICS.ORDERS", list(orders = orders), "snowflake")

# Query parameters, as in my real pipelines
run_mocked(sql, mocks, "snowflake", params = list(start = as.Date("2024-01-01")))
```

I'd also want:
- a tibble back when I pass tibbles;
- `strict = TRUE` by default, and a warning by default for translation problems;
- big mocks loaded into DuckDB directly rather than written into the SQL row by row;
- a row-by-row diff helper when a test fails.

## Verdict

**I'd adopt it at work with caveats.** I'd use it myself for CTE-heavy Snowflake metric queries, mostly `select_cte` and fan-out checks with small hand-made mocks. I wouldn't roll it out to the team yet. Every query we write touches dates and timestamps, and right now that means a multi-round error loop and a silent timezone shift. Schema-qualified names, slowness on sampled data, and silent translation gaps add to that.

**The single change that would most move my answer:** make dates and timestamps just work. That means inferring `Date` and `POSIXct`, with an explicit, documented timezone rule. When a schema really is needed, report every missing column at once as `table.column`, with a copy-pasteable `schemas =` fix.
