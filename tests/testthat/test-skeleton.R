# Placeholder so `R CMD check` has at least one test file to run; testthat
# errors with "No test files found" on an empty tests/testthat/. Delete this
# file as soon as the first real test lands.

test_that("the package can be loaded", {
  expect_true("querytest" %in% loadedNamespaces())
})
