# Skip a test that needs the Python side, unless the environment says Python
# must be there (CI sets QUERYTEST_REQUIRE_PYTHON=true). That turns a missing
# environment into a loud failure instead of a suite that silently tests
# nothing.
skip_if_no_querytest <- function() {
  if (querytest_available()) {
    return(invisible(TRUE))
  }
  if (identical(tolower(Sys.getenv("QUERYTEST_REQUIRE_PYTHON")), "true")) {
    testthat::fail(
      "QUERYTEST_REQUIRE_PYTHON is true but querytest's Python side is unavailable."
    )
  }
  testthat::skip("querytest's Python side is not available")
}

# Encode one column the way a mock would be, for marshalling tests.
enc <- function(x, schemad = FALSE) {
  encode_column(x, "col", "tbl", schemad)
}
