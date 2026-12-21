# Pure-R tests of the Python -> R condition mapping (querytest-r#9).

test_that("each querytest exception maps to its own class under querytest_error", {
  for (py in names(python_error_classes)) {
    err <- tryCatch(
      abort_from_python(list(error_class = py, message = "boom", traceback = "")),
      error = identity
    )
    expect_s3_class(err, unname(python_error_classes[py]))
    expect_s3_class(err, "querytest_error")
    expect_equal(err$python_class, py)
    expect_equal(conditionMessage(err), "boom")
  }
})

test_that("0.2.0's exceptions also carry the R class for that kind of mistake", {
  cls <- function(py, argument = NULL) {
    class(tryCatch(
      abort_from_python(list(error_class = py, message = "boom", traceback = "",
                             argument = argument)),
      error = identity
    ))
  }
  expect_equal(
    cls("MockKeyError", "mocks")[1:3],
    c("querytest_mock_key_error", "querytest_invalid_mocks_error", "querytest_error")
  )
  # querytest-py 0.4.0 has no `schemas` keys: an argument other than
  # "mocks" adds nothing.
  expect_equal(cls("MockKeyError", "schemas")[1:2], c("querytest_mock_key_error", "querytest_error"))
  # The argument comes from the exception's attribute, never the message.
  expect_equal(cls("MockKeyError")[1:2], c("querytest_mock_key_error", "querytest_error"))
  expect_equal(
    cls("SchemaTypeError")[1:3],
    c("querytest_schema_type_error", "querytest_invalid_schemas_error", "querytest_error")
  )
  expect_equal(cls("MultipleStatementsError")[1:2],
               c("querytest_multiple_statements_error", "querytest_error"))
  # querytest-py 0.4.0 removed UnusedSchemaError, and R no longer has the
  # class: were it raised, it would be an unexpected Python error.
  expect_false("UnusedSchemaError" %in% names(python_error_classes))
  expect_equal(cls("UnusedSchemaError")[1:2], c("querytest_python_error", "querytest_error"))
})

test_that("unknown Python exceptions keep their traceback, out of the message", {
  err <- tryCatch(
    abort_from_python(list(error_class = "KeyError", message = "'x'", traceback = "Traceback ...")),
    error = identity
  )
  expect_s3_class(err, "querytest_python_error")
  expect_s3_class(err, "querytest_error")
  expect_equal(err$python_traceback, "Traceback ...")
  expect_no_match(conditionMessage(err), "Traceback")
})

test_that("querytest_available() never errors and returns one logical", {
  expect_length(querytest_available(), 1)
  expect_type(querytest_available(), "logical")
})

test_that("the input errors of querytest-py after 0.2.0 keep their own classes", {
  # querytest-py adds these for input it rejects itself; they must not
  # arrive as querytest_python_error.
  expected <- c(
    InvalidArgumentError = "querytest_invalid_argument_error",
    InvalidMocksError = "querytest_invalid_mocks_error",
    InvalidSchemasError = "querytest_invalid_schemas_error",
    UnsupportedColumnError = "querytest_unsupported_column_error",
    UnsupportedStatementError = "querytest_unsupported_statement_error"
  )
  for (py in names(expected)) {
    err <- tryCatch(
      abort_from_python(list(error_class = py, message = "boom", traceback = "")),
      error = identity
    )
    expect_s3_class(err, expected[[py]])
    expect_false(inherits(err, "querytest_python_error"))
    expect_equal(err$python_class, py)
    expect_equal(conditionMessage(err), "boom")
  }
})

test_that("SQL that is not a SELECT is a querytest_unsupported_statement_error", {
  skip_if_no_querytest()
  mocks <- list(t = data.frame(a = 1L))
  err <- expect_error(
    render_mocked("CREATE TABLE x AS SELECT a FROM t", mocks, "duckdb"),
    class = "querytest_unsupported_statement_error"
  )
  expect_s3_class(err, "querytest_error")
  expect_false(inherits(err, "querytest_python_error"))
  expect_equal(err$python_class, "UnsupportedStatementError")
  expect_match(
    conditionMessage(err),
    "querytest tests SELECT statements (with or without WITH, set operations such as UNION, and VALUES), and this statement is CREATE TABLE.",
    fixed = TRUE
  )
  for (sql in c("INSERT INTO y SELECT a FROM t", "UPDATE t SET a = 2", "DELETE FROM t")) {
    expect_error(
      run_mocked(sql, mocks, "duckdb"),
      class = "querytest_unsupported_statement_error"
    )
  }
})

# Rough edges in messages (querytest-r#49).

test_that("SQL that cannot be parsed says so, in querytest-py's words", {
  skip_if_no_querytest()
  err <- expect_error(
    render_mocked("SELECT a FROM t WHERE (a = 1", list(t = data.frame(a = 1L)), "postgres"),
    class = "querytest_parse_error"
  )
  # The wording querytest-py raises after 0.2.0, and no doubled prefix there.
  expect_match(
    conditionMessage(err),
    "^`sql` could not be parsed as postgres SQL: Expecting \\)\\. Line 1, Col: 28\\."
  )
  expect_no_match(conditionMessage(err), "\033", fixed = TRUE)
  expect_equal(lengths(regmatches(conditionMessage(err), gregexpr("could not be parsed", conditionMessage(err)))), 1L)
})

test_that("types that name none of the mock's columns are an error, with a suggestion", {
  skip_if_no_querytest()
  orders <- data.frame(amount = 1, order_id = 1L, status = "a")
  mocks <- list("billing.orders" = mock_table(orders, types = list(amont = "INT", placed = "DATE")))
  err <- expect_error(
    render_mocked("SELECT amount FROM billing.orders", mocks, "postgres"),
    class = "querytest_mock_shape_error"
  )
  expect_equal(
    conditionMessage(err),
    paste0(
      "`types` of mock `billing.orders` names none of its columns: `amont` ",
      "(did you mean `amount`?), `placed`. Its columns are `amount`, ",
      "`order_id`, `status`. Check that these are this table's types, and ",
      "that each name is one the source dialect resolves to the column, case ",
      "included."
    )
  )
  expect_equal(err$table, "billing.orders")
  expect_equal(err$columns, c("amont", "placed"))
  # Only for a mock the query uses, as in querytest-py, and never by analyze().
  expect_type(
    render_mocked("SELECT 1 AS x FROM u", c(mocks, list(u = data.frame(x = 1L))), "postgres",
                  strict = FALSE),
    "character"
  )
  plan <- analyze("SELECT amount FROM billing.orders", mocks, "postgres")
  expect_equal(plan$ignored_types, list(billing.orders = c("amont", "placed")))
  # One name that matches is enough: the others are ignored.
  mocks <- list("billing.orders" = mock_table(orders, types = list(amont = "INT", amount = "DECIMAL(12, 2)")))
  expect_match(render_mocked("SELECT amount FROM billing.orders", mocks, "postgres"), "DECIMAL(12, 2)", fixed = TRUE)
})

test_that("a mock with no columns says so, not that it has no rows", {
  skip_if_no_querytest()
  err <- expect_error(
    render_mocked("SELECT * FROM t", list(t = data.frame()), "postgres"),
    class = "querytest_missing_schema_error"
  )
  expect_match(conditionMessage(err), "^Mock `t` has no columns")
  expect_no_match(conditionMessage(err), "zero rows")
})

test_that("errors and warnings in expect_query_result() name expect_query_result()", {
  skip_if_no_querytest()
  err <- expect_error(
    expect_query_result("SELECT * FROM t", list(t = data.frame(a = 1L), u = data.frame(a = 1L)),
                        data.frame(a = 1L), "duckdb"),
    class = "querytest_unmocked_table_error"
  )
  expect_identical(conditionCall(err)[[1]], quote(expect_query_result))
  w <- expect_warning(
    expect_query_result("SELECT RANDOM(42) IS NULL AS r FROM t", list(t = data.frame(a = 1L)),
                        data.frame(r = FALSE), "snowflake"),
    class = "querytest_translation_gap_warning"
  )
  expect_identical(conditionCall(w)[[1]], quote(expect_query_result))
})

test_that("integer64 mocks that come back rounded draw a warning", {
  skip_if_no_querytest()
  skip_if_not_installed("bit64")
  id <- bit64::as.integer64(c("9007199254740993", "1"))
  w <- expect_warning(
    out <- run_mocked("SELECT id FROM t", list(t = data.frame(id = id)), "duckdb"),
    class = "querytest_bigint_precision_warning"
  )
  expect_s3_class(w, "querytest_warning")
  expect_equal(w$columns, "id")
  expect_equal(w$mock_columns, "t.id")
  expect_match(conditionMessage(w), "bigint = \"integer64\"", fixed = TRUE)
  # Exact on a connection that returns integer64, and then quiet.
  con <- DBI::dbConnect(duckdb::duckdb(bigint = "integer64"))
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  expect_no_warning(out <- run_mocked("SELECT id FROM t", list(t = data.frame(id = id)), "duckdb", connection = con))
  expect_equal(as.character(out$id), c("9007199254740993", "1"))
  # Small integer64 values are exact as doubles: no warning.
  expect_no_warning(run_mocked("SELECT id FROM t", list(t = data.frame(id = bit64::as.integer64(1:3))), "duckdb"))
})
