# Version sync with querytest-py (querytest-r#12) and the git requirement of
# the install (querytest-r#11).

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

test_that("install_querytest() needs git, and says so", {
  local_mocked_bindings(has_git = function() FALSE)
  expect_error(
    install_querytest(envname = "querytest-test-no-such-env"),
    "needs git",
    class = "querytest_not_installed_error"
  )
})
