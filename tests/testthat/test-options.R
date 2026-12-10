# Project-level defaults (querytest-r#25) and pretty SQL (querytest-r#29).

orders <- data.frame(id = 1:2, amount = c(10L, 5L))

test_that("source_dialect is required unless the option sets it", {
  err <- expect_error(
    render_mocked("SELECT 1", list()),
    class = "querytest_invalid_argument_error"
  )
  # querytest-py's wording, with R's way of setting the option.
  expect_equal(
    conditionMessage(err),
    paste0(
      "`source_dialect` is required: pass the dialect the SQL is written in, ",
      "or set it once for the project with ",
      "`options(querytest.source_dialect = \"postgres\")`."
    )
  )
  expect_equal(err$argument, "source_dialect")
  expect_error(run_mocked("SELECT 1", list()), class = "querytest_invalid_argument_error")
  expect_error(analyze("SELECT 1", list()), class = "querytest_invalid_argument_error")
})

test_that("the source_dialect option is used, and an argument wins over it", {
  skip_if_no_querytest()
  withr::local_options(querytest.source_dialect = "postgres")
  out <- run_mocked("SELECT COUNT(*) AS n FROM orders", list(orders = orders))
  expect_equal(as.integer(out$n), 2L)
  expect_equal(analyze("SELECT * FROM orders", list(orders = orders))$inputs$source_dialect, "postgres")
  expect_equal(analyze("SELECT 1", list(), "duckdb")$inputs$source_dialect, "duckdb")
})

test_that("an option-supplied dialect is validated like an argument", {
  skip_if_no_querytest()
  withr::local_options(querytest.source_dialect = "postgresql")
  expect_error(render_mocked("SELECT 1", list()), "postgres", class = "querytest_invalid_argument_error")
})

test_that("strict is TRUE by default in R, and says how to opt out", {
  skip_if_no_querytest()
  err <- expect_error(
    run_mocked("SELECT * FROM orders", list(orders = orders, ordres = orders), "duckdb"),
    class = "querytest_unmocked_table_error"
  )
  expect_match(conditionMessage(err), "strict = FALSE", fixed = TRUE)
  expect_match(conditionMessage(err), "querytest.strict", fixed = TRUE)
  out <- run_mocked("SELECT * FROM orders", list(orders = orders, ordres = orders), "duckdb",
                    strict = FALSE)
  expect_equal(nrow(out), 2)
})

test_that("the querytest.strict option turns the default off", {
  skip_if_no_querytest()
  withr::local_options(querytest.strict = FALSE)
  out <- render_mocked("SELECT * FROM orders", list(orders = orders, ordres = orders), "duckdb")
  expect_type(out, "character")
  # ...and an explicit argument still wins.
  expect_error(
    render_mocked("SELECT * FROM orders", list(orders = orders, ordres = orders), "duckdb",
                  strict = TRUE),
    class = "querytest_unmocked_table_error"
  )
})

test_that("a bad option value is a classed error", {
  skip_if_no_querytest()
  withr::local_options(querytest.strict = "yes")
  expect_error(render_mocked("SELECT 1", list(), "duckdb"), class = "querytest_invalid_argument_error")
})

test_that("the querytest.connection option configures the default connection", {
  skip_if_no_querytest()
  opened <- list()
  withr::local_options(querytest.connection = function() {
    con <- DBI::dbConnect(duckdb::duckdb(bigint = "integer64"))
    opened[[length(opened) + 1L]] <<- con
    con
  })
  out <- run_mocked("SELECT COUNT(*) AS n FROM orders", list(orders = orders), "postgres")
  expect_s3_class(out$n, "integer64")
  # One connection per call, disconnected afterwards.
  run_mocked("SELECT 1 AS x", list(), "postgres")
  expect_length(opened, 2)
  expect_false(any(vapply(opened, DBI::dbIsValid, logical(1))))
  # The default connection's other rules are unchanged.
  expect_error(
    run_mocked("SELECT * FROM orders JOIN customers USING (id)", list(orders = orders), "duckdb"),
    class = "querytest_passthrough_error"
  )
})

test_that("querytest.connection must be a function returning a DuckDB connection", {
  expect_error(
    withr::with_options(list(querytest.connection = "duckdb"), default_con()),
    "function of no arguments",
    class = "querytest_invalid_argument_error"
  )
  expect_error(
    withr::with_options(list(querytest.connection = function() 42), default_con()),
    "must return a DuckDB connection",
    class = "querytest_invalid_argument_error"
  )
  con <- withr::with_options(list(querytest.connection = NULL), default_con())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  expect_s4_class(con, "duckdb_connection")
})

test_that("pretty = TRUE formats the same query one clause per line", {
  skip_if_no_querytest()
  sql <- "SELECT id, amount FROM orders WHERE amount > 1"
  flat <- render_mocked(sql, list(orders = orders), "duckdb")
  pretty <- render_mocked(sql, list(orders = orders), "duckdb", pretty = TRUE)
  expect_false(grepl("\n", flat))
  expect_gt(length(strsplit(pretty, "\n")[[1]]), 5)
  # Rows are what matter: both run to the same result.
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  expect_equal(DBI::dbGetQuery(con, pretty), DBI::dbGetQuery(con, flat))
  plan <- analyze(sql, list(orders = orders), "duckdb")
  expect_equal(to_sql(plan, pretty = TRUE), pretty)
  expect_equal(
    run_mocked(sql, list(orders = orders), "duckdb", pretty = TRUE),
    run_mocked(sql, list(orders = orders), "duckdb")
  )
})

test_that("pretty = TRUE renders in the target dialect", {
  skip_if_no_querytest()
  plan <- analyze("SELECT x::text AS y FROM t", list(t = data.frame(x = 1L)), "postgres")
  pretty <- to_sql(plan, "duckdb", pretty = TRUE)
  expect_match(pretty, "CAST(x AS TEXT)", fixed = TRUE)
  expect_error(render_mocked("SELECT 1", list(), "duckdb", pretty = NA),
               class = "querytest_invalid_argument_error")
})

test_that("the old querytest.con option is an error that names its replacement", {
  # Set under its old name, a project's default connection would otherwise
  # stop being used without a word (#56).
  withr::local_options(querytest.con = function() DBI::dbConnect(duckdb::duckdb()))
  err <- expect_error(
    run_mocked("SELECT 1 AS x", list(), "duckdb"),
    "`querytest.connection`",
    class = "querytest_invalid_argument_error"
  )
  expect_equal(err$argument, "querytest.con")
  # Whatever connection is passed: the option is a mistake either way.
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  expect_error(
    run_mocked("SELECT 1 AS x", list(), "duckdb", connection = con),
    class = "querytest_invalid_argument_error"
  )
  expect_error(
    expect_query_result("SELECT 1 AS x", list(), data.frame(x = 1), "duckdb"),
    "`querytest.connection`",
    class = "querytest_invalid_argument_error"
  )
})
