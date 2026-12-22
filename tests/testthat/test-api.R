# End-to-end tests through the bridge. These need the Python side, and assert
# on the rows DuckDB returns rather than on exact SQL text, so sqlglot
# formatting changes do not break them (querytest-r#13).

orders <- data.frame(
  id = 1:3,
  status = c("paid", "paid", "refunded"),
  amount = c(10L, 15L, 7L)
)

test_that("run_mocked() runs a query against mock rows", {
  skip_if_no_querytest()
  out <- run_mocked(
    "SELECT status, SUM(amount) AS total FROM orders GROUP BY status ORDER BY status",
    list(orders = orders),
    "duckdb"
  )
  expect_equal(out$status, c("paid", "refunded"))
  expect_equal(as.integer(out$total), c(25L, 7L))
})

test_that("with connection = NULL, other dialects are translated to DuckDB", {
  skip_if_no_querytest()
  out <- run_mocked(
    "SELECT status FROM orders WHERE status ILIKE 'PAID' LIMIT 1",
    list(orders = orders),
    "postgres"
  )
  expect_equal(out$status, "paid")
})

test_that("render_mocked() returns one plain string", {
  skip_if_no_querytest()
  sql <- render_mocked("SELECT * FROM orders", list(orders = orders), "duckdb")
  expect_type(sql, "character")
  expect_length(sql, 1)
  expect_null(attributes(sql))
  expect_match(sql, "UNION ALL")
})

test_that("a multi-line sql vector is joined, as from readLines()", {
  skip_if_no_querytest()
  out <- run_mocked(c("SELECT COUNT(*) AS n", "FROM orders"), list(orders = orders), "duckdb")
  expect_equal(as.integer(out$n), 3L)
})

test_that("mock keys match after dialect normalization", {
  skip_if_no_querytest()
  out <- run_mocked("SELECT COUNT(*) AS n FROM Orders", list(orders = orders), "postgres")
  expect_equal(as.integer(out$n), 3L)
})

test_that("NA round-trips as NULL and integers stay integers", {
  skip_if_no_querytest()
  out <- run_mocked(
    "SELECT x, x IS NULL AS missing FROM t",
    list(t = data.frame(x = c(1L, NA))),
    "duckdb"
  )
  expect_equal(out$missing, c(FALSE, TRUE))
  expect_type(out$x, "integer")
})

test_that("dates and timestamps work with types given", {
  skip_if_no_querytest()
  ev <- data.frame(
    d = as.Date(c("2024-01-31", "2024-02-29")),
    ts = as.POSIXct(c("2024-01-01 12:00:00", "2024-01-01 13:30:00"), tz = "UTC")
  )
  out <- run_mocked(
    "SELECT MAX(d) AS last_d, MAX(ts) - MIN(ts) AS span FROM ev",
    list(ev = mock_table(ev, types = list(d = "DATE", ts = "TIMESTAMP"))),
    "duckdb"
  )
  expect_equal(out$last_d, as.Date("2024-02-29"))
  expect_equal(as.numeric(out$span, units = "mins"), 90)
})

test_that("a TIMESTAMP mock sees the UTC clock", {
  skip_if_no_querytest()
  out <- run_mocked(
    "SELECT CAST(ts AS VARCHAR) AS s FROM ev",
    list(ev = mock_table(
      data.frame(ts = as.POSIXct("2024-01-01 12:00:00", tz = "America/New_York")),
      types = list(ts = "TIMESTAMP")
    )),
    "duckdb"
  )
  expect_equal(out$s, "2024-01-01 17:00:00")
})

test_that("type names accept SQL aliases", {
  skip_if_no_querytest()
  out <- run_mocked(
    "SELECT typeof(x) AS tx, typeof(y) AS ty FROM t",
    list(t = mock_table(
      data.frame(x = 1, y = "a"),
      types = list(x = "integer", y = "character varying")
    )),
    "duckdb"
  )
  expect_equal(out$tx, "INTEGER")
  expect_equal(out$ty, "VARCHAR")
})

test_that("zero-row mocks work with types given, in data frame column order", {
  skip_if_no_querytest()
  out <- run_mocked(
    "SELECT * FROM t",
    list(t = mock_table(
      data.frame(id = integer(), name = character()),
      types = list(name = "TEXT", id = "INT")
    )),
    "duckdb"
  )
  expect_equal(nrow(out), 0)
  expect_equal(names(out), c("id", "name"))
})

test_that("select_cte returns a CTE's rows", {
  skip_if_no_querytest()
  sql <- "WITH paid AS (SELECT * FROM orders WHERE status = 'paid') SELECT COUNT(*) AS n FROM paid"
  out <- run_mocked(sql, list(orders = orders), "duckdb", select_cte = "paid")
  expect_equal(out$id, 1:2)
})

test_that("a supplied connection resolves passthrough tables", {
  skip_if_no_querytest()
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbWriteTable(con, "customers", data.frame(id = 1:2, name = c("ann", "bo")))
  out <- run_mocked(
    "SELECT c.name, o.amount FROM orders o JOIN customers c ON o.id = c.id ORDER BY o.id",
    list(orders = orders),
    "duckdb",
    connection = con
  )
  expect_equal(out$name, c("ann", "bo"))
})

test_that("analyze() returns an inert snapshot that prints unused mocks", {
  skip_if_no_querytest()
  plan <- analyze(
    "SELECT * FROM orders o JOIN customers c ON o.id = c.id",
    list(orders = orders, ordres = orders),
    "duckdb"
  )
  expect_s3_class(plan, "querytest_plan")
  expect_equal(plan$mocked, "orders")
  expect_equal(plan$passthrough, "customers")
  expect_equal(plan$unused_mocks, "ordres")
  expect_false(any(vapply(unlist(plan, recursive = TRUE), inherits, logical(1), "python.builtin.object")))
  expect_output(print(plan), "! unused mocks: ordres")

  restored <- unserialize(serialize(plan, NULL))
  expect_match(to_sql(restored), "__qt_mock__orders")
})

test_that("to_sql() and translation_gaps() work on a plan", {
  skip_if_no_querytest()
  plan <- analyze("SELECT a / b AS r FROM t", list(), "postgres")
  expect_equal(plan$cte_names, character())
  expect_length(translation_gaps(plan, "duckdb"), 1)
  expect_length(translation_gaps(plan), 0)
  # Asking for another dialect by name is not a surprise: to_sql() is silent,
  # as Python's RewritePlan.to_sql() is (#55).
  expect_no_warning(sql <- to_sql(plan, target_dialect = "duckdb"))
  expect_type(sql, "character")
})

test_that("every Python-side error arrives as its classed R condition", {
  skip_if_no_querytest()
  one <- list(t = data.frame(x = 1L))
  # Dates, NaN and Inf are typed by inference (#23, #30); what is left of
  # AmbiguousTypeError is a NaN that the target cannot store (SQLite).
  expect_error(to_sql(analyze("SELECT * FROM t", list(t = data.frame(x = NaN)), "duckdb"), "sqlite"),
               class = "querytest_ambiguous_type_error")
  expect_error(render_mocked("SELECT * FROM t", list(t = data.frame(x = NA)), "duckdb"),
               class = "querytest_missing_schema_error")
  expect_error(render_mocked("SELECT * FROM t", list(t = data.frame()), "duckdb"),
               class = "querytest_missing_schema_error")
  expect_error(render_mocked("SELECT * FROM t", list(t = mock_table(one$t, types = list(y = "INT"))), "duckdb"),
               class = "querytest_mock_shape_error")
  expect_error(render_mocked("SELECT * FROM t", list(t = mock_table(one$t, types = list(x = "INT", X = "INT"))), "duckdb"),
               class = "querytest_invalid_schemas_error")
  expect_error(render_mocked("SELECT * FROM t", c(one, list(u = one$t)), "duckdb", strict = TRUE),
               class = "querytest_unmocked_table_error")
  expect_error(render_mocked("SELECT * FROM t", one, "duckdb", select_cte = "nope"),
               class = "querytest_unknown_cte_error")
  expect_error(run_mocked("SELECT a / b FROM t", one, "postgres", strict_translation = TRUE),
               class = "querytest_unfaithful_translation_error")
  expect_error(render_mocked("SELECT (", list(), "duckdb"), class = "querytest_parse_error")
  expect_error(render_mocked("SELECT * FROM t", list(t = mock_table(one$t, types = list(x = "INTEGR"))), "duckdb"),
               class = "querytest_invalid_schemas_error")
})

test_that("run_mocked() guards the default connection", {
  skip_if_no_querytest()
  expect_error(
    run_mocked("SELECT * FROM orders JOIN customers USING (id)", list(orders = orders), "duckdb"),
    class = "querytest_passthrough_error"
  )
})

test_that("bad arguments are classed errors", {
  skip_if_no_querytest()
  expect_error(render_mocked(1, list(), "duckdb"), class = "querytest_invalid_argument_error")
  expect_error(render_mocked("SELECT 1", list(), NA), class = "querytest_invalid_argument_error")
  expect_error(render_mocked("SELECT 1", list(), "duckdb", strict = NA), class = "querytest_invalid_argument_error")
  expect_error(to_sql(list()), class = "querytest_invalid_argument_error")
})
