# Behaviour that arrives with querytest-py 0.2.0: its new exception classes,
# end to end, and the rewrite changes the R package relies on.

df <- data.frame(id = 1:2)

test_that("a malformed or duplicate mocks key is a classed invalid-mocks error", {
  skip_if_no_querytest()
  for (mocks in list(list(`raw orders` = df), list(Orders = df, orders = df))) {
    err <- expect_error(
      render_mocked("SELECT * FROM raw.orders", mocks, "postgres"),
      class = "querytest_mock_key_error"
    )
    expect_s3_class(err, "querytest_invalid_mocks_error")
    expect_s3_class(err, "querytest_error")
    expect_equal(err$python_class, "MockKeyError")
    expect_null(err$python_traceback)
  }
  expect_error(analyze("SELECT * FROM t", list(`t AS x` = df), "postgres"),
               class = "querytest_invalid_mocks_error")
})

test_that("a malformed or duplicate schemas key is a classed invalid-schemas error", {
  skip_if_no_querytest()
  for (schemas in list(list(`raw orders` = c(id = "INT")),
                       list(T = c(id = "INT"), t = c(id = "INT")))) {
    err <- expect_error(
      render_mocked("SELECT * FROM t", list(t = df), "postgres", schemas = schemas),
      class = "querytest_mock_key_error"
    )
    expect_s3_class(err, "querytest_invalid_schemas_error")
    expect_false(inherits(err, "querytest_invalid_mocks_error"))
  }
})

test_that("multi-statement SQL is a classed error; a trailing semicolon is fine", {
  skip_if_no_querytest()
  expect_error(
    run_mocked("SELECT COUNT(*) FROM t; SELECT 2", list(t = df), "postgres"),
    class = "querytest_multiple_statements_error"
  )
  out <- run_mocked("SELECT COUNT(*) AS n FROM t; -- done", list(t = df), "postgres")
  expect_equal(as.integer(out$n), 2L)
})

test_that("Python's UnusedSchemaError maps through the bridge", {
  skip_if_no_querytest()
  # R checks this before calling Python, so call the bridge directly.
  mocks <- list(t = list(list(name = "id", kind = "plain", values = list(1L))))
  err <- tryCatch(
    bridge_call("render", "SELECT * FROM t", mocks, "duckdb", NULL,
                list(u = list(id = "INT")), TRUE, FALSE, NULL),
    error = identity
  )
  expect_s3_class(err, "querytest_unused_schema_error")
  expect_equal(err$python_class, "UnusedSchemaError")
})

test_that("qualified column references to a mocked table work", {
  skip_if_no_querytest()
  out <- run_mocked("SELECT orders.id FROM orders ORDER BY 1", list(orders = df), "postgres")
  expect_equal(out$id, 1:2)
  out <- run_mocked(
    "SELECT analytics.orders.id FROM analytics.orders ORDER BY 1",
    list(analytics.orders = df), "postgres"
  )
  expect_equal(out$id, 1:2)
})

test_that("mock column names that are not bare identifiers work", {
  skip_if_no_querytest()
  m <- list(t = data.frame(`order id` = 1L, `select` = 2L, check.names = FALSE))
  out <- run_mocked('SELECT "order id" + "select" AS s FROM t', m, "postgres")
  expect_equal(as.integer(out$s), 3L)
})

test_that("execution errors translate suffixed mock CTE names", {
  skip_if_no_querytest()
  # `a.b` and `a__b` share a base CTE name, so one is suffixed.
  err <- expect_error(
    run_mocked("SELECT x.nope FROM a.b x JOIN a__b y USING (id)",
               list(a.b = df, a__b = df), "postgres"),
    class = "querytest_execution_error"
  )
  expect_no_match(conditionMessage(err), "__qt_mock__")
})

test_that("parameterized and nested schema types are sent as written (#27)", {
  skip_if_no_querytest()
  # The money case: a bare DECIMAL is DuckDB's DECIMAL(18,3) and rounds.
  fx <- data.frame(rate = c(1.2345, 0.0001), amt = c(100L, 100L))
  sql <- "SELECT rate, amt * rate AS converted, typeof(rate) AS ty FROM fx"
  out <- run_mocked(sql, list(fx = fx), "postgres", schemas = list(fx = c(rate = "DECIMAL(18,4)")))
  expect_equal(as.numeric(out$rate), c(1.2345, 0.0001))
  expect_equal(as.numeric(out$converted), c(123.45, 0.01))
  expect_equal(out$ty[[1]], "DECIMAL(18,4)")
  bare <- run_mocked(sql, list(fx = fx), "postgres", schemas = list(fx = c(rate = "decimal")))
  expect_equal(bare$ty[[1]], "DECIMAL(18,3)")

  out <- run_mocked(
    "SELECT typeof(a) AS a, typeof(b) AS b, typeof(c) AS c, typeof(d) AS d FROM t",
    list(t = data.frame(a = "x", b = NA_character_, c = "2024-01-01 12:00:00.123", d = NA)),
    "postgres",
    schemas = list(t = c(a = "varchar(10)", b = "INT[]", c = "TIMESTAMP(3)", d = "STRUCT(Ab INT)"))
  )
  expect_equal(out$a, "VARCHAR")
  expect_equal(out$b, "INTEGER[]")
  expect_match(out$c, "^TIMESTAMP")
  # Field-name case survives: R no longer upper-cases type strings.
  expect_match(out$d, "Ab", fixed = TRUE)
})

test_that("an unknown schema type is an R error with a suggestion", {
  skip_if_no_querytest()
  err <- expect_error(
    render_mocked("SELECT * FROM t", list(t = data.frame(x = 1L)), "duckdb",
                  schemas = list(t = c(x = "DECIMLA(18,2)"))),
    "Did you mean `DECIMAL`",
    class = "querytest_schema_type_error"
  )
  expect_s3_class(err, "querytest_invalid_schemas_error")
})

test_that("Python's SchemaTypeError maps through the bridge", {
  skip_if_no_querytest()
  # R checks types before calling Python, so call the bridge directly.
  mocks <- list(t = list(list(name = "id", kind = "plain", values = list(1L))))
  err <- tryCatch(
    bridge_call("analyze", "SELECT * FROM t", mocks, "duckdb", list(t = list(id = "INTEGR"))),
    error = identity
  )
  expect_s3_class(err, "querytest_schema_type_error")
  expect_s3_class(err, "querytest_invalid_schemas_error")
  expect_equal(err$python_class, "SchemaTypeError")
})
