# Version sync with querytest-py (querytest-r#12), and what
# install_querytest() installs and from which Python.

test_that("the supported range runs from the pin to the next minor", {
  expect_equal(querytest_py_supported("0.1.0"), c(min = "0.1.0", below = "0.2.0"))
  expect_equal(querytest_py_supported("v0.2.3"), c(min = "0.2.3", below = "0.3.0"))
  expect_equal(querytest_py_supported("1.4.0"), c(min = "1.4.0", below = "1.5.0"))
  expect_equal(querytest_py_supported(), c(min = "0.2.0", below = "0.3.0"))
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
    "install_querytest(force = TRUE)",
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
  expect_warning(
    check_querytest_version("1.0.0", c(min = "0.1.0", below = "0.2.0")),
    class = "querytest_python_version_warning"
  )
})

test_that("the installed querytest-py is the pinned version", {
  # Catches a pin that was bumped without the environment, or the reverse.
  # In CI the environment is built from the pin by install_querytest().
  skip_if_no_querytest()
  found <- installed_querytest_version()
  expect_silent(check_querytest_version(found))
  expect_equal(as.character(release_version(found)), querytest_py_version)
})

test_that("the type names the docs use resolve against the live sqlglot", {
  # SqlglotType is generated from sqlglot, so its names can drift without
  # either package changing.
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

test_that("install_querytest() installs one version from PyPI", {
  expect_equal(querytest_requirement("0.2.0"), "querytest==0.2.0")
  expect_equal(querytest_requirement("0.3.0rc1"), "querytest==0.3.0rc1")
  expect_equal(
    querytest_requirement(querytest_py_version),
    paste0("querytest==", querytest_py_version)
  )
})

test_that("a `version` that is not a version number is rejected before anything is touched", {
  bad <- list(
    "main", "v0.2.0", ">=0.2", "", NA_character_, c("0.2.0", "0.2.1"), 0.2,
    "git+https://github.com/joekirincic/querytest-py"
  )
  for (version in bad) {
    err <- expect_error(
      install_querytest(envname = "querytest-test-no-such-env", version = version),
      "`version` must be a single version number",
      fixed = TRUE,
      class = "querytest_invalid_argument_error"
    )
    expect_equal(err$argument, "version")
  }
  expect_false(reticulate::virtualenv_exists("querytest-test-no-such-env"))
})

# No machine has a Python this new, so reticulate finds none and the uv
# fallback is what gets exercised.
no_such_python <- ">=3.99"

test_that("without uv, a missing Python is an error that suggests uv", {
  local_mocked_bindings(find_uv = function() "")
  expect_error(
    find_starter_python(no_such_python),
    "install uv",
    class = "querytest_not_installed_error"
  )
})

test_that("a Python uv already has is used without installing another", {
  local_mocked_bindings(
    find_uv = function() "uv",
    uv_find_python = function(uv, python_version) "/uv/python3.99",
    uv_install_python = function(uv, version) stop("should not install")
  )
  expect_equal(find_starter_python(no_such_python), "/uv/python3.99")
})

test_that("a Python uv installs is found by asking uv, not reticulate", {
  # reticulate before 1.44.0 cannot see uv's Pythons (querytest-r review).
  installed <- character()
  local_mocked_bindings(
    find_uv = function() "uv",
    uv_find_python = function(uv, python_version) {
      if (length(installed)) "/uv/python3.99" else NULL
    },
    uv_install_python = function(uv, version) {
      installed <<- version
      TRUE
    }
  )
  expect_message(
    starter <- find_starter_python(no_such_python),
    "installing 3.99 with uv"
  )
  expect_equal(starter, "/uv/python3.99")
  expect_equal(installed, "3.99")
})

test_that("when uv cannot install Python, the error does not suggest installing uv", {
  local_mocked_bindings(
    find_uv = function() "uv",
    uv_find_python = function(uv, python_version) NULL,
    uv_install_python = function(uv, version) FALSE
  )
  err <- expect_error(
    suppressMessages(find_starter_python(no_such_python)),
    "uv could not install one",
    class = "querytest_not_installed_error"
  )
  expect_no_match(conditionMessage(err), "install uv", fixed = TRUE)
})

test_that("a Python that cannot create a virtual environment is passed over", {
  # Ubuntu 24.04's own Python is 3.12, but has no pip, venv or libpython.
  local_mocked_bindings(
    virtualenv_starter = function(version, all) {
      data.frame(path = c("/usr/bin/python3.99", "/opt/python3.99"))
    },
    .package = "reticulate"
  )
  local_mocked_bindings(can_create_virtualenv = function(python) python == "/opt/python3.99")
  expect_equal(find_starter_python(no_such_python), "/opt/python3.99")

  # With none usable, uv is the next resort, and then an error naming them.
  local_mocked_bindings(
    can_create_virtualenv = function(python) FALSE,
    find_uv = function() "uv",
    uv_find_python = function(uv, python_version) "/uv/python3.99"
  )
  expect_equal(find_starter_python(no_such_python), "/uv/python3.99")

  local_mocked_bindings(find_uv = function() "")
  expect_error(
    find_starter_python(no_such_python),
    "/usr/bin/python3.99",
    fixed = TRUE,
    class = "querytest_not_installed_error"
  )
})

test_that("can_create_virtualenv() is FALSE, quietly, for a Python that cannot", {
  expect_silent(ok <- can_create_virtualenv(tempfile("no-such-python")))
  expect_false(ok)
})

test_that("uv_find_python() returns NULL when uv has no such Python", {
  uv <- find_uv()
  skip_if_not(nzchar(uv), "uv is not installed")
  expect_null(uv_find_python(uv, no_such_python))
})
