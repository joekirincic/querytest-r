# Errors raised while executing the rewritten SQL (querytest-r#33).

info <- list(
  mock_columns = list(raw.orders = c("id", "amount"), customers = c("id", "currency")),
  passthrough = c("analytics.fx"),
  source_dialect = "postgres",
  target_dialect = "duckdb"
)

test_that("internal mock CTE names are translated back to table names", {
  msg <- 'Values list "x" ... FROM __qt_mock__raw__orders AS o JOIN __qt_mock__customers'
  expect_equal(
    translate_mock_names(msg, c("raw.orders", "customers")),
    'Values list "x" ... FROM raw.orders AS o JOIN customers'
  )
  expect_equal(translate_mock_names("FROM __qt_mock__a__b", character()), "FROM a.b")
})

test_that("suffixed and sanitized mock CTE names translate too (querytest-py 0.2.0)", {
  expect_equal(
    translate_mock_names("FROM __qt_mock__orders_2 AS orders JOIN __qt_mock__orders",
                         c("orders", "orders_2x")),
    "FROM orders AS orders JOIN orders"
  )
  expect_equal(
    translate_mock_names("FROM __qt_mock__my_proj__raw__orders AS o", "my-proj.raw.orders"),
    "FROM my-proj.raw.orders AS o"
  )
  # A mock literally named orders_2 wins its own exact name.
  expect_equal(
    translate_mock_names("__qt_mock__orders_2 __qt_mock__orders", c("orders", "orders_2")),
    "orders_2 orders"
  )
})

test_that("a column that no mock has gets a hint naming the mocks", {
  for (msg in c(
    'Binder Error: Referenced column "colour" not found in FROM clause!',
    'Binder Error: Values list "o" does not have a column named "colour"',
    'ERROR: column "colour" does not exist',
    "ERROR: column o.colour does not exist"
  )) {
    h <- execution_hints(msg, info)
    expect_length(h, 1)
    expect_match(h, "No mock has a column `colour`", fixed = TRUE)
    expect_match(h, "`raw.orders` (`id`, `amount`)", fixed = TRUE)
  }
})

test_that("no column hint when some mock has the column, or nothing is mocked", {
  expect_length(execution_hints('Referenced column "currency" not found', info), 0)
  expect_length(execution_hints('Referenced column "CURRENCY" not found', info), 0)
  none <- info
  none$mock_columns <- list()
  expect_length(execution_hints('Referenced column "colour" not found', none), 0)
})

test_that("an unknown function points at source_dialect", {
  for (msg in c(
    "Catalog Error: Scalar Function with name iff does not exist!",
    "ERROR: function iff(boolean, unknown, unknown) does not exist"
  )) {
    h <- execution_hints(msg, info)
    expect_length(h, 1)
    expect_match(h, "`iff` is not a function", fixed = TRUE)
    expect_match(h, '`source_dialect`', fixed = TRUE)
    expect_match(h, '"postgres"', fixed = TRUE)
  }
})

test_that("a missing table gets a hint only when it is a passthrough table", {
  h <- execution_hints("Catalog Error: Table with name fx does not exist!", info)
  expect_match(h, "`fx` is a passthrough table", fixed = TRUE)
  h <- execution_hints('ERROR: relation "analytics.fx" does not exist', info)
  expect_length(h, 1)
  expect_length(execution_hints("Catalog Error: Table with name nope does not exist!", info), 0)
})

test_that("a conversion error gets a hint about mock values", {
  for (msg in c(
    "Conversion Error: Could not convert string 'x' to INT32",
    'ERROR: invalid input syntax for type integer: "x"'
  )) {
    expect_match(execution_hints(msg, info), "could not be converted", fixed = TRUE)
  }
})

test_that("an unrecognised error gets no hint", {
  expect_length(execution_hints("Something else went wrong", info), 0)
})

test_that("an execution error is classed, carries the SQL and the parent", {
  skip_if_no_querytest()
  o <- data.frame(id = 1:2, amount = c(10L, 20L))
  err <- expect_error(
    run_mocked("SELECT o.currency FROM raw.orders o", list(raw.orders = o), "postgres"),
    class = "querytest_execution_error"
  )
  expect_s3_class(err, "querytest_error")
  expect_false(inherits(err, "rlang_error"))
  expect_match(err$sql, "__qt_mock__")
  expect_s3_class(err$parent, "error")
  expect_match(err$hint, "No mock has a column `currency`", fixed = TRUE)
  msg <- conditionMessage(err)
  expect_match(msg, "^The database could not run the rewritten query")
  expect_no_match(msg, "__qt_mock__")
  expect_match(msg, "raw.orders", fixed = TRUE)
  expect_match(msg, "`sql` field", fixed = TRUE)

  caught <- tryCatch(
    run_mocked("SELECT IFF(amount > 10, 'a', 'b') AS x FROM orders", list(orders = o), "postgres"),
    querytest_error = function(e) e
  )
  expect_s3_class(caught, "querytest_execution_error")
  expect_match(caught$hint, "`iff` is not a function", fixed = TRUE)

  err <- expect_error(
    run_mocked("SELECT id FROM t",
               list(t = mock_table(data.frame(id = c("12", "x")), types = list(id = "INT"))),
               "duckdb"),
    class = "querytest_execution_error"
  )
  expect_match(err$hint, "could not be converted", fixed = TRUE)
})

test_that("execution errors are wrapped on a supplied connection too", {
  skip_if_no_querytest()
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  err <- expect_error(
    run_mocked("SELECT * FROM orders JOIN fx USING (id)", list(orders = data.frame(id = 1L)),
               "duckdb", connection = con),
    class = "querytest_execution_error"
  )
  expect_match(err$hint, "`fx` is a passthrough table", fixed = TRUE)
})

test_that("an extension DuckDB cannot download gets a hint naming it", {
  msg <- paste0(
    "Extension Autoloading Error: An error occurred while trying to automatically ",
    "install the required extension 'icu:\nFailed to download extension \"icu\" at URL ",
    "\"http://extensions.duckdb.org/v2.0.1/linux_amd64/icu.duckdb_extension.gz\""
  )
  info <- list(mock_columns = list(), passthrough = character(),
               source_dialect = "postgres", target_dialect = "duckdb")
  hint <- execution_hints(msg, info)
  expect_length(hint, 1)
  expect_match(hint, "DuckDB needed its `icu` extension for this query and could not download it", fixed = TRUE)
  expect_match(hint, "`current_date`", fixed = TRUE)
  expect_match(hint, "?duckdb::duckdb_storage", fixed = TRUE)
})

test_that("an extension download failure from a real query gets the hint", {
  skip_if_no_querytest()
  # Where ICU is already installed or can be downloaded, there is no error.
  res <- tryCatch(
    run_mocked("SELECT current_setting('TimeZone') AS tz", list(), "duckdb"),
    querytest_execution_error = identity
  )
  skip_if_not(inherits(res, "querytest_execution_error"), "DuckDB loaded ICU here")
  expect_match(res$hint, "`icu` extension", fixed = TRUE)
})

test_that("a function the engine lacks after translation gets a translation hint", {
  info <- list(mock_columns = list(), passthrough = character(),
               source_dialect = "snowflake", target_dialect = "duckdb")
  msg <- "Catalog Error: Aggregate Function with name ratio_to_report does not exist!"
  hint <- execution_hints(msg, info)
  expect_match(hint, "`ratio_to_report` is not a function in DuckDB, which ran the query translated from \"snowflake\"", fixed = TRUE)
  expect_match(hint, "`connection` to a database that speaks \"snowflake\"", fixed = TRUE)
  # Untranslated, the question is still whether `sql` is in that dialect.
  info$target_dialect <- "snowflake"
  expect_match(execution_hints(msg, info), "Is `sql` really written in \"snowflake\"?", fixed = TRUE)
})

test_that("SQLite's errors get the same hints", {
  info <- list(mock_columns = list(t = "a"), passthrough = "u",
               source_dialect = "postgres", target_dialect = "sqlite")
  expect_match(execution_hints("no such column: b", info), "No mock has a column `b`", fixed = TRUE)
  expect_match(execution_hints("no such column: t.b", info), "No mock has a column `b`", fixed = TRUE)
  expect_match(execution_hints("no such function: ratio_to_report", info), "`ratio_to_report`", fixed = TRUE)
  expect_match(execution_hints("no such table: u", info), "`u` is a passthrough table", fixed = TRUE)
})

test_that("SQLite's errors from a real query get the hints", {
  skip_if_no_querytest()
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite())
  withr::defer(DBI::dbDisconnect(con))
  err <- expect_error(
    run_mocked("SELECT b FROM t", list(t = data.frame(a = 1L)), "sqlite", connection = con),
    class = "querytest_execution_error"
  )
  expect_match(err$hint, "No mock has a column `b`", fixed = TRUE)
  err <- expect_error(
    run_mocked("SELECT * FROM t JOIN u ON t.a = u.a", list(t = data.frame(a = 1L)), "sqlite",
               connection = con),
    class = "querytest_execution_error"
  )
  expect_match(err$hint, "`u` is a passthrough table", fixed = TRUE)
})
