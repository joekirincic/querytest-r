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
enc <- function(x) {
  encode_column(x, "col", "tbl")
}

# Replace `name` in the Python module `module` until the calling test ends, by
# what the Python expression `value` gives, or remove it with `value = NULL`.
# In `value`, `_qt_old` is what is replaced.
local_python_attr <- function(module, name, value = NULL, env = parent.frame()) {
  m <- reticulate::import(module, convert = FALSE)
  old <- reticulate::py_get_attr(m, name)
  main <- reticulate::import_main(convert = FALSE)
  reticulate::py_set_attr(main, "_qt_old", old)
  if (is.null(value)) {
    reticulate::py_del_attr(m, name)
  } else {
    reticulate::py_set_attr(m, name, reticulate::py_eval(value, convert = FALSE))
  }
  withr::defer(reticulate::py_set_attr(m, name, old), envir = env)
}

# Which of `columns` each of `names` types, as R gets it from querytest.
link <- function(columns, names, dialect, nrow = 1L) {
  df <- as.data.frame(
    stats::setNames(rep(list(rep(1L, nrow)), length(columns)), columns),
    check.names = FALSE, optional = TRUE
  )
  split <- list(
    rows = list(t = df),
    types = list(t = stats::setNames(rep("INT", length(names)), names))
  )
  match_mock_types(split, dialect)$t
}
