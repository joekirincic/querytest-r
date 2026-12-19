# Version sync with querytest-py (querytest-r#12), and how the package asks
# reticulate for Python.

test_that("the supported range runs from the pin to the next minor", {
  expect_equal(querytest_py_supported("0.1.0"), c(min = "0.1.0", below = "0.2.0"))
  expect_equal(querytest_py_supported("v0.2.3"), c(min = "0.2.3", below = "0.3.0"))
  expect_equal(querytest_py_supported("1.4.0"), c(min = "1.4.0", below = "1.5.0"))
  expect_equal(querytest_py_supported(), c(min = "0.3.0", below = "0.4.0"))
})

test_that("a version inside the range passes silently", {
  range <- c(min = "0.1.0", below = "0.2.0")
  for (v in c("0.1.0", "0.1.9", "0.1.1rc1", "0.1.0.dev3+g12ab")) {
    expect_silent(check_querytest_version(v, range))
  }
})

test_that("an older version is a classed error naming the fix", {
  err <- expect_error(
    check_querytest_version("0.0.9", c(min = "0.1.0", below = "0.2.0")),
    "reticulate::py_install(\"querytest>=0.3.0\")",
    fixed = TRUE,
    class = "querytest_python_version_error"
  )
  expect_s3_class(err, "querytest_error")
  expect_equal(err$found, "0.0.9")
  expect_match(conditionMessage(err), ">= 0.1.0, < 0.2.0", fixed = TRUE)
})

test_that("a newer version warns", {
  w <- expect_warning(
    check_querytest_version("0.2.0", c(min = "0.1.0", below = "0.2.0")),
    class = "querytest_python_version_warning"
  )
  expect_s3_class(w, "querytest_warning")
  expect_match(conditionMessage(w), "py_require(\"querytest<0.2.0\")", fixed = TRUE)
  expect_warning(
    check_querytest_version("1.0.0", c(min = "0.1.0", below = "0.2.0")),
    class = "querytest_python_version_warning"
  )
})

test_that("the installed querytest-py is in the tested range", {
  # reticulate installs the newest querytest-py, so in CI this is what notices
  # a release that the R package has not caught up with.
  skip_if_no_querytest()
  expect_silent(check_querytest_version(installed_querytest_version()))
})

test_that("the type names the docs use resolve against the live sqlglot", {
  # querytest's type enum (QueryTestType; SqlglotType in 0.2.0) is generated
  # from sqlglot, so its names can drift without either package changing.
  skip_if_no_querytest()
  documented <- c(
    "INT", "INTEGER", "BIGINT", "DOUBLE", "DECIMAL", "NUMERIC", "TEXT",
    "VARCHAR", "BOOLEAN", "DATE", "TIMESTAMP", "TIMESTAMPTZ"
  )
  # Every dialect the docs lean on: since #27 a bare DECIMAL (which sqlglot
  # expands to DECIMAL(18,3) in DuckDB and Snowflake) is accepted everywhere.
  for (dialect in c("postgres", "duckdb", "snowflake")) {
    resolved <- resolve_type_names(list(t = stats::setNames(documented, documented)), dialect)
    expect_equal(unname(resolved[documented]), rep(TRUE, length(documented)), label = dialect)
  }
  # The base names the "did you mean" suggestions draw on are live too.
  expect_true(all(c("INT", "BIGINT", "DOUBLE", "DECIMAL", "TEXT", "VARCHAR",
                    "BOOLEAN", "DATE", "TIMESTAMP", "TIMESTAMPTZ") %in% sqlglot_type_names()))
})

test_that("loading the package declares what it needs from Python", {
  declared <- reticulate::py_require()
  expect_true("querytest>=0.3.0" %in% declared$packages)
  from_querytest <- Filter(function(x) x$requested_from == "querytest", declared$history)
  expect_equal(from_querytest[[1L]]$python_version, ">=3.12")
})

test_that("a check as CRAN runs it does not start Python", {
  withr::local_envvar("_R_CHECK_PACKAGE_NAME_" = "somepackage", NOT_CRAN = NA)
  local_mocked_bindings(py_available = function(...) FALSE, .package = "reticulate")
  local_mocked_bindings(querytest_module = function() started <<- TRUE)
  started <- FALSE
  expect_false(querytest_available())
  expect_false(started)
})

test_that("errors reticulate recovers from are shown only if no Python works", {
  # What reticulate does with a broken environment it finds on the way.
  local_mocked_bindings(
    querytest_module = function() {
      try(stop("broken r-reticulate"))
      if (fail) stop("no Python") else "querytest"
    }
  )
  fail <- FALSE
  shown <- capture.output(module <- import_querytest(), type = "message")
  expect_equal(module, "querytest")
  expect_equal(shown, character())

  fail <- TRUE
  shown <- capture.output(
    expect_error(import_querytest(), "no Python"),
    type = "message"
  )
  expect_match(shown, "broken r-reticulate", all = FALSE)
  expect_null(getOption("try.outFile"))
})

test_that("only R CMD check without NOT_CRAN counts as CRAN", {
  as_cran <- function(check, not_cran) {
    withr::local_envvar("_R_CHECK_PACKAGE_NAME_" = check, NOT_CRAN = not_cran)
    checking_as_cran()
  }
  expect_true(as_cran("somepackage", NA))
  expect_true(as_cran("somepackage", "false"))
  expect_false(as_cran("somepackage", "true"))
  expect_false(as_cran(NA, NA))
})

test_that("a Python without querytest is an error that says which and what to do", {
  missing <- "ModuleNotFoundError: No module named 'querytest'\nRun `reticulate::py_last_error()`"
  msg <- python_unavailable_message(
    missing,
    list(python = "/proj/.venv/bin/python", forced = "VIRTUAL_ENV")
  )
  expect_match(msg, "No module named 'querytest'", fixed = TRUE)
  expect_no_match(msg, "py_last_error", fixed = TRUE)
  expect_match(msg, "/proj/.venv/bin/python (chosen by VIRTUAL_ENV)", fixed = TRUE)
  expect_match(msg, "Sys.setenv(RETICULATE_PYTHON = \"managed\")", fixed = TRUE)
  expect_match(msg, "reticulate::py_install(\"querytest>=0.3.0\")", fixed = TRUE)

  # An environment named r-reticulate is used without being "forced".
  msg <- python_unavailable_message(missing, list(python = "/r-reticulate/bin/python"))
  expect_no_match(msg, "chosen by", fixed = TRUE)
})

test_that("a Python reticulate manages gets different advice", {
  # Another package started it before querytest was loaded.
  msg <- python_unavailable_message("nope", list(python = "/uv/python", ephemeral = TRUE))
  expect_match(msg, "Restart R and run `library(querytest)`", fixed = TRUE)
  expect_no_match(msg, "managed", fixed = TRUE)
  # It never started, for example with no internet connection.
  expect_match(python_unavailable_message("nope"), "could not start Python .* nope")
})

test_that("an import that fails is a querytest_not_installed_error", {
  local_mocked_bindings(py_available = function(...) FALSE, .package = "reticulate")
  local_mocked_bindings(querytest_module = function() stop("no Python here"))
  old <- the$bridge
  withr::defer(the$bridge <- old)
  the$bridge <- NULL
  err <- expect_error(bridge(), "no Python here", class = "querytest_not_installed_error")
  expect_s3_class(err, "querytest_error")
  expect_equal(conditionMessage(err$parent), "no Python here")
})

test_that("loading sets up a delayed import that passes on reticulate's error", {
  old <- the$querytest
  withr::defer(the$querytest <- old)
  local_mocked_bindings(
    py_require = function(...) NULL,
    import = function(module, delay_load = FALSE, ...) {
      list(module = module, delay_load = delay_load)
    },
    .package = "reticulate"
  )
  .onLoad("lib", "querytest")
  expect_equal(the$querytest$module, "querytest")
  expect_error(the$querytest$delay_load$on_error(simpleError("why")), "why")
})

test_that("loading with Python running but no querytest warns and does not fail", {
  old <- the$querytest
  withr::defer(the$querytest <- old)
  the$querytest <- NULL
  local_mocked_bindings(
    py_require = function(...) NULL,
    import = function(module, ...) stop("No module named 'querytest'"),
    py_available = function(...) TRUE,
    py_config = function() list(python = "/uv/python", ephemeral = TRUE),
    .package = "reticulate"
  )
  expect_warning(
    .onLoad("lib", "querytest"),
    "Restart R and run `library(querytest)`",
    fixed = TRUE,
    class = "querytest_not_installed_warning"
  )
  expect_null(the$querytest)
})

test_that("a module that could not be imported at load is tried again", {
  old <- the$querytest
  withr::defer(the$querytest <- old)
  the$querytest <- NULL
  local_mocked_bindings(
    import = function(module, ...) stop("still missing"),
    .package = "reticulate"
  )
  expect_error(querytest_module(), "still missing")
})

test_that("the bridge finds querytest's type enum under either name", {
  # querytest-py renamed SqlglotType to QueryTestType after 0.2.0. R asks for
  # querytest>=0.3.0, which has the new name; the bridge still looks for both.
  skip_if_no_querytest()
  find <- bridge()$`_type_enum`
  module <- function(...) {
    m <- reticulate::import("types")$SimpleNamespace()
    enums <- list(...)
    for (name in names(enums)) {
      reticulate::py_set_attr(
        m, name,
        reticulate::py_eval(sprintf("__import__('enum').Enum('%s', ['DATE'])", enums[[name]]))
      )
    }
    m
  }
  enum_name <- function(e) reticulate::py_to_r(reticulate::py_get_attr(e, "__name__"))
  expect_equal(enum_name(find(module(QueryTestType = "New"))), "New")
  expect_equal(enum_name(find(module(SqlglotType = "Old"))), "Old")
  # Both present: the new name wins.
  expect_equal(enum_name(find(module(QueryTestType = "New", SqlglotType = "Old"))), "New")
  expect_error(find(module()), "neither QueryTestType nor SqlglotType")
  # And the installed querytest's, whichever it is called.
  expect_true(all(c("DATE", "TIMESTAMPTZ", "DECIMAL") %in% sqlglot_type_names()))
})
