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
