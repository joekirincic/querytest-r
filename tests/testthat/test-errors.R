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
  cls <- function(py, msg = "boom") {
    class(tryCatch(
      abort_from_python(list(error_class = py, message = msg, traceback = "")),
      error = identity
    ))
  }
  expect_equal(
    cls("MockKeyError", "mocks key 'raw orders' is not a valid table name")[1:3],
    c("querytest_mock_key_error", "querytest_invalid_mocks_error", "querytest_error")
  )
  expect_equal(
    cls("MockKeyError", "mocks keys 'a' and 'A' both normalize to 'a'")[1:2],
    c("querytest_mock_key_error", "querytest_invalid_mocks_error")
  )
  expect_equal(
    cls("MockKeyError", "schemas key 'x y' is not a valid table name")[1:2],
    c("querytest_mock_key_error", "querytest_invalid_schemas_error")
  )
  expect_equal(
    cls("MockKeyError", "schemas keys 'x' and 'X' both normalize to 'x'")[1:2],
    c("querytest_mock_key_error", "querytest_invalid_schemas_error")
  )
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
