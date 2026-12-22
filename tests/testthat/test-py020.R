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

test_that("multi-statement SQL is a classed error; a trailing semicolon is fine", {
  skip_if_no_querytest()
  expect_error(
    run_mocked("SELECT COUNT(*) FROM t; SELECT 2", list(t = df), "postgres"),
    class = "querytest_multiple_statements_error"
  )
  out <- run_mocked("SELECT COUNT(*) AS n FROM t; -- done", list(t = df), "postgres")
  expect_equal(as.integer(out$n), 2L)
})

test_that("Python's refusal of `schemas` maps through the bridge's choke point", {
  skip_if_no_querytest()
  # R refuses `schemas` itself before calling Python, so call querytest's
  # analyze() through the bridge's error capture directly. querytest-py
  # 0.4.0 refuses it even as None.
  qt <- reticulate::import("querytest", convert = TRUE)
  result <- bridge()$`_call`(
    qt$analyze, "SELECT * FROM t", reticulate::dict(t = list(reticulate::dict(id = 1L))),
    "duckdb", schemas = NULL
  )
  expect_equal(result$argument, "schemas")
  err <- tryCatch(abort_from_python(result), error = identity)
  expect_s3_class(err, "querytest_invalid_argument_error")
  expect_equal(err$python_class, "InvalidArgumentError")
  expect_match(conditionMessage(err), "mock_table", fixed = TRUE)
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

test_that("a mock column name in double quotes is quoted in the rewrite", {
  skip_if_no_querytest()
  # What vignette("querytest") tells you to do for a mixed-case column on an
  # engine that folds case. Unquoted, the mock column would be OrderId, which
  # Postgres reads as orderid and Snowflake as ORDERID.
  m <- list(orders = data.frame(`"OrderId"` = 1:2, check.names = FALSE))
  sql <- 'SELECT "OrderId" FROM orders'
  for (dialect in c("postgres", "snowflake")) {
    expect_match(render_mocked(sql, m, dialect), '1 AS "OrderId"', fixed = TRUE)
  }
  expect_no_match(
    render_mocked(sql, list(orders = data.frame(OrderId = 1:2)), "postgres"),
    'AS "OrderId"',
    fixed = TRUE
  )
  # `types` names the column the same way, or by its exact name.
  typed <- function(name) {
    list(orders = mock_table(m$orders, types = stats::setNames(list("BIGINT"), name)))
  }
  expect_match(
    render_mocked(sql, typed('"OrderId"'), "postgres"),
    'CAST(1 AS BIGINT) AS "OrderId"',
    fixed = TRUE
  )
  expect_match(
    render_mocked(sql, typed("OrderId"), "postgres"),
    'CAST(1 AS BIGINT) AS "OrderId"',
    fixed = TRUE
  )
  expect_equal(run_mocked(sql, m, "postgres")$OrderId, 1:2)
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

test_that("parameterized and nested types are sent as written (#27)", {
  skip_if_no_querytest()
  # The money case: a bare DECIMAL is DuckDB's DECIMAL(18,3) and rounds.
  fx <- data.frame(rate = c(1.2345, 0.0001), amt = c(100L, 100L))
  sql <- "SELECT rate, amt * rate AS converted, typeof(rate) AS ty FROM fx"
  out <- run_mocked(sql, list(fx = mock_table(fx, types = list(rate = "DECIMAL(18,4)"))), "postgres")
  expect_equal(as.numeric(out$rate), c(1.2345, 0.0001))
  expect_equal(as.numeric(out$converted), c(123.45, 0.01))
  expect_equal(out$ty[[1]], "DECIMAL(18,4)")
  # That rounding is a translation gap: a bare Postgres NUMERIC is unbounded.
  # The warning lists exactly what translation_gaps() does.
  bare_mocks <- list(fx = mock_table(fx, types = list(rate = "decimal")))
  gaps <- translation_gaps(analyze(sql, bare_mocks, "postgres"), "duckdb")
  expect_match(gaps, "NUMERIC without a precision", fixed = TRUE)
  w <- expect_warning(
    bare <- run_mocked(sql, bare_mocks, "postgres"),
    class = "querytest_translation_gap_warning"
  )
  expect_equal(w$gaps, gaps)
  expect_equal(bare$ty[[1]], "DECIMAL(18,3)")

  out <- run_mocked(
    "SELECT typeof(a) AS a, typeof(b) AS b, typeof(c) AS c, typeof(d) AS d FROM t",
    list(t = mock_table(
      data.frame(a = "x", b = NA_character_, c = "2024-01-01 12:00:00.123", d = NA),
      types = list(a = "varchar(10)", b = "INT[]", c = "TIMESTAMP(3)", d = "STRUCT(Ab INT)")
    )),
    "postgres"
  )
  expect_equal(out$a, "VARCHAR")
  expect_equal(out$b, "INTEGER[]")
  expect_match(out$c, "^TIMESTAMP")
  # Field-name case survives: R no longer upper-cases type strings.
  expect_match(out$d, "Ab", fixed = TRUE)
})

test_that("an unknown type is an R error with a suggestion", {
  skip_if_no_querytest()
  err <- expect_error(
    render_mocked("SELECT * FROM t",
                  list(t = mock_table(data.frame(x = 1L), types = list(x = "DECIMLA(18,2)"))),
                  "duckdb"),
    "Did you mean `DECIMAL`",
    class = "querytest_schema_type_error"
  )
  expect_s3_class(err, "querytest_invalid_schemas_error")
})

test_that("Python's SchemaTypeError maps through the bridge", {
  skip_if_no_querytest()
  # R checks types before calling Python, so call the bridge directly, with
  # the types for its `mock_table()`.
  mocks <- list(t = list(list(name = "id", kind = "plain", values = list(1L))))
  err <- tryCatch(
    bridge_call("analyze", "SELECT * FROM t", mocks, "duckdb", list(t = list(id = "INTEGR"))),
    error = identity
  )
  expect_s3_class(err, "querytest_schema_type_error")
  expect_s3_class(err, "querytest_invalid_schemas_error")
  expect_equal(err$python_class, "SchemaTypeError")
})

test_that("a bare DECIMAL or NUMERIC type works in every dialect", {
  skip_if_no_querytest()
  # The pre-0.2.0 R path rejected these as parameterized under duckdb and
  # snowflake.
  for (dialect in c("duckdb", "snowflake", "postgres")) {
    for (type in c("DECIMAL", "NUMERIC", "decimal")) {
      expect_type(
        render_mocked("SELECT x FROM t",
                      list(t = mock_table(data.frame(x = 1.5), types = list(x = type))),
                      dialect),
        "character"
      )
    }
  }
})

test_that("the translation warning lists exactly translation_gaps()", {
  skip_if_no_querytest()
  sql <- "SELECT EXTRACT(NANOSECOND FROM tm) AS n, a / b AS r FROM t"
  untyped <- list(t = data.frame(tm = "10:00:00", a = 1L, b = 2L))
  mocks <- list(t = mock_table(untyped$t, types = list(tm = "TIME")))
  plan <- analyze(sql, mocks, "snowflake")
  gaps <- translation_gaps(plan, "duckdb")
  # 0.2.0 sees mocked column types: the NANOSECOND gap exists only because
  # `types` makes the mock column a TIME.
  expect_true(any(grepl("NANOSECOND is not supported with TIME type", gaps)))
  expect_false(any(grepl(
    "NANOSECOND",
    translation_gaps(analyze(sql, untyped, "snowflake"), "duckdb")
  )))
  w <- expect_warning(
    run_mocked(sql, mocks, "snowflake"),
    class = "querytest_translation_gap_warning"
  )
  expect_equal(w$gaps, gaps)
  # run_mocked() translates to DuckDB for the default connection, and with
  # strict_translation stops before running anything.
  err <- expect_error(
    run_mocked(sql, mocks, "snowflake", strict_translation = TRUE),
    class = "querytest_unfaithful_translation_error"
  )
  # querytest-py's own message.
  expect_equal(
    conditionMessage(err),
    paste0("strict translation: constructs not provably faithful to duckdb: ",
           paste(gaps, collapse = "; "))
  )
  expect_no_warning(render_mocked(sql, mocks, "snowflake"))
})
