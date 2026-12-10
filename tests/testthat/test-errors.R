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
  expect_equal(
    cls("MockKeyError", "schemas")[1:3],
    c("querytest_mock_key_error", "querytest_invalid_schemas_error", "querytest_error")
  )
  # The argument comes from the exception's attribute, never the message.
  expect_equal(cls("MockKeyError")[1:2], c("querytest_mock_key_error", "querytest_error"))
  expect_equal(
    cls("SchemaTypeError")[1:3],
    c("querytest_schema_type_error", "querytest_invalid_schemas_error", "querytest_error")
  )
  expect_equal(cls("MultipleStatementsError")[1:2],
               c("querytest_multiple_statements_error", "querytest_error"))
  expect_equal(cls("UnusedSchemaError")[1:2],
               c("querytest_unused_schema_error", "querytest_error"))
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
    UnsupportedColumnError = "querytest_unsupported_column_error"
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
