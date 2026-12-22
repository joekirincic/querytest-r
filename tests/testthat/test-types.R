# End-to-end typing of mock columns: inference from R classes (querytest-r#23),
# POSIXct rendering (#24) and integer64 (#26). Assertions use DuckDB's
# typeof() and the returned R values, never the SQL text.

test_that("Date and POSIXct columns need no types", {
  skip_if_no_querytest()
  # The analyst's two-table query that needed three failed runs.
  users <- data.frame(
    user_id = 1:2,
    signup_date = as.Date(c("2024-01-01", "2024-01-05")),
    last_login = as.POSIXct(c("2024-02-01 10:00:00", "2024-02-02 11:00:00"), tz = "UTC")
  )
  orders <- data.frame(order_id = 1:2, user_id = 1:2, order_date = as.Date(c("2024-01-02", "2024-01-09")))
  out <- run_mocked(
    "SELECT u.user_id, o.order_date - u.signup_date AS days_to_first,
            typeof(u.signup_date) AS td, typeof(u.last_login) AS tt
     FROM users u JOIN orders o USING (user_id) ORDER BY 1",
    list(users = users, orders = orders),
    "postgres"
  )
  expect_equal(as.numeric(out$days_to_first), c(1, 4))
  expect_equal(unique(out$td), "DATE")
  expect_equal(unique(out$tt), "TIMESTAMP")
})

test_that("a type given with mock_table() beats inference", {
  skip_if_no_querytest()
  out <- run_mocked(
    "SELECT typeof(d) AS td FROM t",
    list(t = mock_table(data.frame(d = as.Date("2024-01-01")), types = list(d = "VARCHAR"))),
    "duckdb"
  )
  expect_equal(out$td, "VARCHAR")
})

test_that("a zero-row mock needs no types and keeps its column classes", {
  skip_if_no_querytest()
  df <- data.frame(
    id = integer(), amount = double(), status = character(), paid = logical(),
    day = as.Date(character()), at = as.POSIXct(character(), tz = "UTC")
  )
  out <- run_mocked("SELECT * FROM t", list(t = df), "duckdb")
  expect_equal(nrow(out), 0)
  expect_equal(names(out), names(df))
  expect_type(out$id, "integer")
  expect_type(out$amount, "double")
  expect_type(out$status, "character")
  expect_type(out$paid, "logical")
  expect_s3_class(out$day, "Date")
  expect_s3_class(out$at, "POSIXct")
})

test_that("types for some columns of a zero-row mock are fine, in data frame order", {
  skip_if_no_querytest()
  df <- data.frame(id = integer(), name = character())
  out <- run_mocked(
    "SELECT * FROM t", list(t = mock_table(df, types = list(name = "TEXT", extra = "INT"))), "duckdb"
  )
  # The data frame decides the columns: `extra` is ignored.
  expect_equal(names(out), c("id", "name"))
})

test_that("a mock with no columns takes them all from its types", {
  skip_if_no_querytest()
  out <- run_mocked(
    "SELECT * FROM t",
    list(t = mock_table(data.frame(), types = list(id = "INT", name = "TEXT", day = querytest_type("DATE")))),
    "duckdb"
  )
  expect_equal(nrow(out), 0)
  expect_equal(names(out), c("id", "name", "day"))
  expect_type(out$id, "integer")
  expect_s3_class(out$day, "Date")
})

test_that("typed NA columns are inferred; a bare NA still needs a type", {
  skip_if_no_querytest()
  out <- run_mocked(
    "SELECT typeof(a) AS ta, typeof(b) AS tb, typeof(c) AS tc FROM t",
    list(t = data.frame(a = NA_integer_, b = NA_character_, c = as.Date(NA))),
    "duckdb"
  )
  expect_equal(c(out$ta, out$tb, out$tc), c("INTEGER", "VARCHAR", "DATE"))
  expect_error(
    run_mocked("SELECT * FROM t", list(t = data.frame(x = NA)), "duckdb"),
    class = "querytest_missing_schema_error"
  )
})

test_that("inference fills in beside a differently-cased types name", {
  skip_if_no_querytest()
  out <- run_mocked(
    "SELECT typeof(id) AS ti, typeof(d) AS td FROM orders",
    list(orders = mock_table(data.frame(id = 1L, d = as.Date("2024-01-01")), types = list(ID = "BIGINT"))),
    "postgres"
  )
  expect_equal(c(out$ti, out$td), c("BIGINT", "DATE"))
})

test_that("POSIXct values round-trip as the same instant", {
  skip_if_no_querytest()
  tzless <- withr::with_timezone("America/New_York", as.POSIXct("2024-03-10 06:00:00"))
  cols <- list(
    tzless = tzless,
    utc = as.POSIXct("2024-01-31 23:30:00", tz = "UTC"),
    ny = as.POSIXct("2024-01-31 23:30:00", tz = "America/New_York")
  )
  # The tz-less column also draws a querytest_timezone_warning (#45), tested
  # in test-warnings.R; here only the round trip matters.
  quietly <- function(expr) {
    suppressWarnings(expr, classes = "querytest_timezone_warning")
  }
  for (name in names(cols)) {
    ts <- cols[[name]]
    out <- quietly(run_mocked("SELECT ts FROM t", list(t = data.frame(ts = ts)), "duckdb"))
    expect_equal(as.numeric(out$ts), as.numeric(ts), label = name)
    out <- quietly(run_mocked(
      "SELECT ts FROM t",
      list(t = mock_table(data.frame(ts = ts), types = list(ts = "TIMESTAMPTZ"))),
      "duckdb"
    ))
    expect_equal(as.numeric(out$ts), as.numeric(ts), label = paste(name, "TIMESTAMPTZ"))
  }
})

test_that("rendered SQL does not depend on the machine's time zone", {
  skip_if_no_querytest()
  ts <- as.POSIXct("2024-03-10 06:00:00", tz = "UTC")
  render <- function(tz) withr::with_timezone(tz, render_mocked(
    "SELECT * FROM t", list(t = data.frame(ts = ts)), "duckdb"
  ))
  expect_equal(render("America/Los_Angeles"), render("Asia/Kolkata"))
  expect_match(render("UTC"), "2024-03-10 06:00:00+00:00", fixed = TRUE)
})

test_that("integer64 mock columns are exact BIGINTs end to end", {
  skip_if_no_querytest()
  skip_if_not_installed("bit64")
  ids <- bit64::as.integer64(c("9007199254740993", "1", NA))
  con <- DBI::dbConnect(duckdb::duckdb(bigint = "integer64"))
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  out <- run_mocked(
    "SELECT id, typeof(id) AS ty, CAST(id AS VARCHAR) AS s FROM t",
    list(t = data.frame(id = ids)),
    "duckdb",
    connection = con
  )
  expect_equal(unique(out$ty), "BIGINT")
  expect_equal(out$s, c("9007199254740993", "1", NA))
  expect_true(bit64::identical.integer64(out$id, ids))
})

test_that("NaN and Inf need no types and round-trip (#30)", {
  skip_if_no_querytest()
  x <- c(1.5, NaN, Inf, -Inf)
  out <- run_mocked(
    "SELECT x, isnan(x) AS nan, typeof(x) AS ty FROM t",
    list(t = data.frame(x = x)),
    "duckdb"
  )
  expect_identical(out$x, x)
  expect_equal(out$nan, c(FALSE, TRUE, FALSE, FALSE))
  expect_equal(unique(out$ty), "DOUBLE")
  s <- run_mocked("SELECT SUM(x) AS s FROM t", list(t = data.frame(x = c(1, Inf))), "postgres")
  expect_equal(s$s, Inf)
  s <- run_mocked("SELECT SUM(x) AS s FROM t", list(t = data.frame(x = c(1, NaN))), "postgres")
  expect_true(is.nan(s$s))
  # With a type given, as written.
  out <- run_mocked("SELECT x FROM t", list(t = mock_table(data.frame(x = x), types = list(x = "FLOAT"))),
                    "postgres")
  expect_identical(out$x, x)
})

test_that("a double column is a DOUBLE, so its arithmetic is floating point", {
  skip_if_no_querytest()
  mocks <- list(t = data.frame(price = 0.1, qty = 3L))
  sql <- render_mocked("SELECT price FROM t", mocks, "duckdb")
  expect_match(sql, "CAST(0.1 AS DOUBLE)", fixed = TRUE)
  out <- run_mocked(
    "SELECT price * qty AS total, typeof(price) AS ty FROM t", mocks, "duckdb"
  )
  # As in R, and not the 0.3 a DECIMAL would give.
  expect_identical(out$total, 0.1 * 3)
  expect_equal(out$ty, "DOUBLE")
})

test_that("a zero-row mock's columns that are one column are named as columns", {
  skip_if_no_querytest()
  df <- data.frame(x = integer(), X = character(), y = integer(), check.names = FALSE)
  for (m in list(df, mock_table(df, types = list(y = "BIGINT")))) {
    err <- expect_error(
      render_mocked("SELECT * FROM t", list(t = m), "duckdb"),
      class = "querytest_mock_shape_error"
    )
    expect_equal(err$table, "t")
    expect_equal(err$columns, c("x", "X"))
    expect_equal(
      conditionMessage(err),
      paste0(
        "Mock `t` has no rows, and its columns `x`, `X` are the same column ",
        "in duckdb, `x`. A mock with no rows is made from its column names ",
        "alone, so it cannot have both: keep only one of them."
      )
    )
    expect_no_match(conditionMessage(err), "types")
    # querytest-py raises it from analyze() too, so R does.
    expect_error(analyze("SELECT * FROM t", list(t = m), "duckdb"), class = "querytest_mock_shape_error")
  }
  # With no other column.
  two <- list(t = data.frame(x = integer(), X = character(), check.names = FALSE))
  err <- expect_error(render_mocked("SELECT * FROM t", two, "duckdb"), class = "querytest_mock_shape_error")
  expect_equal(err$columns, c("x", "X"))
  # Different columns where the dialect keeps case, quoted.
  quoted <- data.frame(`"X"` = integer(), x = integer(), check.names = FALSE)
  expect_type(render_mocked('SELECT * FROM t', list(t = quoted), "postgres"), "character")
  # With rows, the row keys are the columns and both are rendered, as in
  # querytest-py.
  expect_match(
    render_mocked("SELECT * FROM t", list(t = data.frame(x = 1L, X = "a", check.names = FALSE)), "duckdb"),
    "1 AS x, 'a' AS X",
    fixed = TRUE
  )
})
