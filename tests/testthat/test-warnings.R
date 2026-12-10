# Translation gaps, querytest's own and sqlglot's warnings alike, reach R as
# one classed warning per run_mocked() call (querytest-r#25, #37), worded as
# Python's TranslationGapWarning (#55), instead of going to Python's stderr,
# and strict_translation makes them an error. to_sql() is silent.

# A gap on a mocked table, so run_mocked() can run it on the default
# connection: DuckDB's RANDOM() takes no seed.
seed_sql <- "SELECT RANDOM(42) AS r FROM t"
seed_mocks <- list(t = data.frame(x = 1L))
seed_gap <- "RANDOM with seed is not supported in DuckDB"

# A gap that depends on a mocked column's type: there is one only when
# `schemas` makes `tm` a TIME.
nano_sql <- "SELECT EXTRACT(NANOSECOND FROM tm) AS n FROM t"
nano_mocks <- list(t = data.frame(tm = "10:00:00"))
nano_schemas <- list(t = c(tm = "TIME"))
nano_gap <- "Parameter NANOSECOND is not supported with TIME type in DuckDB"

collect_warnings <- function(expr) {
  ws <- list()
  value <- withCallingHandlers(
    expr,
    warning = function(w) {
      ws[[length(ws) + 1L]] <<- w
      invokeRestart("muffleWarning")
    }
  )
  list(value = value, warnings = ws)
}

test_that("a sqlglot warning becomes a querytest_translation_gap_warning", {
  skip_if_no_querytest()
  w <- expect_warning(
    out <- run_mocked(seed_sql, seed_mocks, "snowflake"),
    class = "querytest_translation_gap_warning"
  )
  expect_equal(nrow(out), 1)
  expect_s3_class(w, "querytest_warning")
  # querytest-py's message, word for word, with the arguments written the R
  # way.
  expect_equal(
    conditionMessage(w),
    paste0(
      "run_mocked() runs this query on an in-memory DuckDB database (no ",
      "`connection`), so it translated it from snowflake to duckdb, and these ",
      "constructs may not keep their snowflake meaning: ", seed_gap, ". Pass ",
      "`strict_translation = TRUE` to raise instead, or `connection =` to a ",
      "snowflake database to run it untranslated."
    )
  )
  expect_equal(w$gaps, seed_gap)
  expect_equal(w$dialect, "duckdb")
})

test_that("every gap of a call arrives in one warning", {
  skip_if_no_querytest()
  sql <- "SELECT RANDOM(42) AS r, EXTRACT(NANOSECOND FROM tm) AS n FROM t"
  got <- collect_warnings(
    run_mocked(sql, nano_mocks, "snowflake", schemas = nano_schemas)
  )
  expect_length(got$warnings, 1)
  w <- got$warnings[[1]]
  expect_s3_class(w, "querytest_translation_gap_warning")
  expect_equal(w$gaps, c(nano_gap, seed_gap))
  expect_match(conditionMessage(w), paste0(nano_gap, "; ", seed_gap, ". Pass"), fixed = TRUE)
})

test_that("a gap can come from a mocked column's type", {
  skip_if_no_querytest()
  w <- expect_warning(
    run_mocked(nano_sql, nano_mocks, "snowflake", schemas = nano_schemas),
    class = "querytest_translation_gap_warning"
  )
  expect_equal(w$gaps, nano_gap)
  # Without the schema entry the column is a string, and there is no gap.
  expect_equal(
    translation_gaps(analyze(nano_sql, nano_mocks, "snowflake"), "duckdb"),
    character()
  )
})

test_that("sqlglot warnings are translation gaps", {
  skip_if_no_querytest()
  plan <- analyze(seed_sql, seed_mocks, "snowflake")
  expect_equal(translation_gaps(plan, "duckdb"), seed_gap)
  expect_equal(translation_gaps(plan), character())
  expect_error(
    run_mocked(seed_sql, seed_mocks, "snowflake", strict_translation = TRUE),
    seed_gap,
    class = "querytest_unfaithful_translation_error"
  )
})

test_that("the querytest.strict_translation option makes gaps an error", {
  skip_if_no_querytest()
  withr::local_options(querytest.strict_translation = TRUE)
  expect_error(
    run_mocked(seed_sql, seed_mocks, "snowflake"),
    class = "querytest_unfaithful_translation_error"
  )
  # An explicit argument wins over the option.
  expect_warning(
    run_mocked(seed_sql, seed_mocks, "snowflake", strict_translation = FALSE),
    class = "querytest_translation_gap_warning"
  )
})

test_that("sqlglot warnings no longer reach Python's stderr", {
  skip_if_no_querytest()
  out <- reticulate::py_capture_output(
    suppressWarnings(run_mocked(seed_sql, seed_mocks, "snowflake")),
    type = "stderr"
  )
  expect_equal(out, "")
})

test_that("only run_mocked() warns; to_sql() is silent, as in Python", {
  skip_if_no_querytest()
  plan <- analyze(seed_sql, seed_mocks, "snowflake")
  # Asking for another dialect by name is not a surprise (#55).
  expect_no_warning(to_sql(plan, "duckdb"))
  expect_no_warning(to_sql(plan))
  expect_warning(
    run_mocked(seed_sql, seed_mocks, "snowflake"),
    class = "querytest_translation_gap_warning"
  )
})

test_that("a select_cte run reports each gap once", {
  skip_if_no_querytest()
  sql <- paste0("WITH x AS (", seed_sql, ") SELECT * FROM x")
  got <- collect_warnings(run_mocked(sql, seed_mocks, "snowflake", select_cte = "x"))
  expect_length(got$warnings, 1)
  expect_equal(got$warnings[[1]]$gaps, seed_gap)
})

test_that("a query sqlglot translates cleanly signals nothing", {
  skip_if_no_querytest()
  expect_no_warning(run_mocked("SELECT 1 AS x", list(), "postgres"))
})

test_that("render_mocked() renders in the source dialect, so it has no gaps", {
  skip_if_no_querytest()
  expect_no_warning(sql <- render_mocked(seed_sql, seed_mocks, "snowflake"))
  expect_equal(sql, to_sql(analyze(seed_sql, seed_mocks, "snowflake")))
  # With strict_translation = TRUE there would be nothing to raise on.
  withr::local_options(querytest.strict_translation = TRUE)
  expect_no_error(render_mocked(seed_sql, seed_mocks, "snowflake"))
})

test_that("the warning names where the query ran and every gap, sorted", {
  w <- tryCatch(
    signal_translation_gaps(c("g2", "g1"), "postgres", "sqlite", "your SQLite connection"),
    warning = identity
  )
  expect_s3_class(w, "querytest_translation_gap_warning")
  expect_equal(
    conditionMessage(w),
    paste0(
      "run_mocked() runs this query on your SQLite connection, so it ",
      "translated it from postgres to sqlite, and these constructs may not ",
      "keep their postgres meaning: g1; g2. Pass `strict_translation = TRUE` ",
      "to raise instead, or `connection =` to a postgres database to run it ",
      "untranslated."
    )
  )
  expect_equal(w$gaps, c("g1", "g2"))
  expect_equal(w$dialect, "sqlite")
  expect_no_warning(signal_translation_gaps(character(), "postgres", "duckdb", "x"))
  expect_equal(engine_description(NULL), "an in-memory DuckDB database (no `connection`)")
})

# A mock date-time column with no time zone (querytest-r#45): its instant
# depends on the machine, so querytest says so, once per call.

notz <- function(x = "2024-01-31 21:00:00") as.POSIXct(x)
utc <- function(x = "2024-01-31 21:00:00") as.POSIXct(x, tz = "UTC")

test_that("date-times with no time zone are found", {
  withr::local_envvar(TZ = NA)
  expect_true(has_no_time_zone(notz()))
  expect_true(has_no_time_zone(as.POSIXct("2024-01-31 21:00:00", tz = "")))
  expect_true(has_no_time_zone(Sys.time()))
  expect_true(has_no_time_zone(c(utc(), notz())))
  expect_true(has_no_time_zone(c(notz(), NA)))
  expect_true(has_no_time_zone(as.POSIXlt("2024-01-31 21:00:00")))
  expect_true(has_no_time_zone(strptime("2024-01-31 21:00", "%Y-%m-%d %H:%M")))
})

test_that("date-times with a time zone, and empty columns, are not", {
  expect_false(has_no_time_zone(utc()))
  expect_false(has_no_time_zone(as.POSIXct("2024-01-31 21:00:00", tz = "America/New_York")))
  expect_false(has_no_time_zone(as.POSIXlt("2024-01-31 21:00:00", tz = "UTC")))
  expect_false(has_no_time_zone(as.POSIXct(character())))
  expect_false(has_no_time_zone(as.POSIXct(NA)))
  expect_false(has_no_time_zone(as.Date("2024-01-31")))
  expect_false(has_no_time_zone("2024-01-31 21:00:00"))
  expect_false(has_no_time_zone(1706734800))
})

test_that("every column with no time zone is listed as table.column", {
  mocks <- list(
    events = data.frame(id = 1L, ts = notz(), at = utc()),
    orders = data.frame(placed = notz(), shipped = notz())
  )
  expect_equal(
    tzless_datetime_columns(mocks),
    data.frame(
      table = c("events", "orders", "orders"),
      column = c("ts", "placed", "shipped")
    )
  )
  expect_equal(nrow(tzless_datetime_columns(list(t = data.frame(a = 1L)))), 0L)
})

test_that("the warning names the columns and how to fix them", {
  withr::local_timezone("Asia/Tokyo")
  w <- expect_warning(
    signal_tzless_datetimes(c("events.ts", "orders.placed")),
    class = "querytest_timezone_warning"
  )
  expect_s3_class(w, "querytest_warning")
  expect_equal(w$columns, c("events.ts", "orders.placed"))
  msg <- conditionMessage(w)
  expect_match(msg, "^2 mock date-time columns have no time zone")
  expect_match(msg, "  * events.ts\n  * orders.placed\n", fixed = TRUE)
  expect_match(msg, "(here Asia/Tokyo)", fixed = TRUE)
  expect_match(msg, 'tz = "UTC"', fixed = TRUE)
  expect_match(msg, 'attr(x, "tzone") <- "UTC"', fixed = TRUE)
  expect_no_warning(signal_tzless_datetimes(character()))
})

test_that("a mock with no time zone warns once per call, on any machine", {
  skip_if_no_querytest()
  sql <- "SELECT e.ts, o.placed FROM events e, orders o"
  mocks <- list(
    events = data.frame(ts = notz(), id = 1L),
    orders = data.frame(placed = notz(), at = utc())
  )
  for (zone in c("UTC", "Asia/Tokyo", "America/Los_Angeles")) {
    withr::with_timezone(zone, {
      got <- collect_warnings(run_mocked(sql, mocks, "duckdb"))
    })
    expect_length(got$warnings, 1)
    w <- got$warnings[[1]]
    expect_s3_class(w, "querytest_timezone_warning")
    expect_equal(w$columns, c("events.ts", "orders.placed"), label = zone)
    expect_match(conditionMessage(w), paste0("(here ", zone, ")"), fixed = TRUE)
  }
})

test_that("every path that renders mocks warns, and the others do not", {
  skip_if_no_querytest()
  sql <- "SELECT ts FROM t"
  mocks <- list(t = data.frame(ts = notz()))
  expect_warning(render_mocked(sql, mocks, "duckdb"), class = "querytest_timezone_warning")
  expect_warning(run_mocked(sql, mocks, "duckdb"), class = "querytest_timezone_warning")
  expect_warning(
    expect_query_result(sql, mocks, data.frame(ts = notz()), "duckdb"),
    class = "querytest_timezone_warning"
  )
  plan <- expect_no_warning(analyze(sql, mocks, "duckdb"))
  expect_no_warning(translation_gaps(plan, "postgres"))
  expect_warning(to_sql(plan), class = "querytest_timezone_warning")
})

test_that("a column with a zone, or a mock the query does not use, is quiet", {
  skip_if_no_querytest()
  expect_no_warning(
    run_mocked("SELECT ts FROM t", list(t = data.frame(ts = utc())), "duckdb")
  )
  expect_no_warning(
    run_mocked(
      "SELECT ts FROM t",
      list(t = data.frame(ts = utc()), unused = data.frame(ts = notz())),
      "duckdb",
      strict = FALSE
    )
  )
  # Empty and all-NA columns are the same instant (none) everywhere.
  expect_no_warning(
    run_mocked(
      "SELECT ts FROM t",
      list(t = data.frame(ts = as.POSIXct(c(NA, NA)))),
      "duckdb"
    )
  )
})

test_that("the warning can be silenced by class", {
  skip_if_no_querytest()
  expect_no_warning(suppressWarnings(
    run_mocked("SELECT ts FROM t", list(t = data.frame(ts = notz())), "duckdb"),
    classes = "querytest_timezone_warning"
  ))
})
