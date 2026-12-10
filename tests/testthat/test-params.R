# Bind parameters on run_mocked(), as in Python querytest (querytest-py#61).

# A connection that is neither DuckDB nor SQLite, and records what it is sent.
params_env <- new.env(parent = asNamespace("DBI"))
methods::setClass("qtParamsConnection", contains = "DBIConnection",
                  slots = c(log = "environment"), where = params_env)
methods::setMethod("dbIsValid", "qtParamsConnection",
                   function(dbObj, ...) TRUE, where = params_env)
methods::setMethod("dbGetQuery", c("qtParamsConnection", "character"),
                   function(conn, statement, ...) {
                     conn@log$calls <- c(conn@log$calls, list(list(sql = statement, args = list(...))))
                     data.frame(ok = TRUE)
                   }, where = params_env)
params_con <- function() methods::new("qtParamsConnection", log = new.env())

m <- list(t = data.frame(a = c(7L, 3L), s = c("50%", "x")))

test_that("positional parameters run on the default connection and on DuckDB", {
  skip_if_no_querytest()
  out <- run_mocked("SELECT s FROM t WHERE a = %s", m, "postgres", params = list(7L))
  expect_equal(out$s, "50%")
  # An atomic vector works too, and `?` is DuckDB's own.
  expect_equal(run_mocked("SELECT s FROM t WHERE a = ?", m, "duckdb", params = 3L)$s, "x")
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  out <- run_mocked("SELECT s FROM t WHERE a = $1 OR a = $2 ORDER BY a", m, "postgres",
                    connection = con, params = list(3L, 7L))
  expect_equal(out$s, c("x", "50%"))
})

test_that("a % in a mock value comes back unchanged with params", {
  skip_if_no_querytest()
  out <- run_mocked("SELECT s FROM t WHERE a > %s ORDER BY a", m, "postgres", params = list(0L))
  expect_equal(out$s, c("x", "50%"))
})

test_that("a wrong number of values is the engine's error", {
  skip_if_no_querytest()
  expect_error(
    run_mocked("SELECT s FROM t WHERE a = %s", m, "postgres", params = list(1L, 2L)),
    class = "querytest_execution_error"
  )
})

test_that("named parameters on DuckDB get a hint: its R driver binds by position", {
  skip_if_no_querytest()
  err <- expect_error(
    run_mocked("SELECT s FROM t WHERE a = %(x)s", m, "postgres", params = list(x = 7L)),
    class = "querytest_execution_error"
  )
  expect_match(err$hint, "binds parameters by position only", fixed = TRUE)
})

test_that("SQLite takes named and positional parameters", {
  skip_if_no_querytest()
  skip_if_not_installed("RSQLite")
  con <- DBI::dbConnect(RSQLite::SQLite())
  withr::defer(DBI::dbDisconnect(con))
  expect_equal(
    run_mocked("SELECT s FROM t WHERE a = %(c)s", m, "postgres", connection = con, params = list(c = 7L))$s,
    "50%"
  )
  expect_equal(
    run_mocked("SELECT s FROM t WHERE a = %s", m, "postgres", connection = con, params = list(3L))$s,
    "x"
  )
  # A numbered placeholder ($1 from Postgres becomes @1) needs an unnamed list.
  expect_equal(
    run_mocked("SELECT s FROM t WHERE a = $1", m, "postgres", connection = con, params = list(3L))$s,
    "x"
  )
})

test_that("params reach the driver unchanged, and not at all without them", {
  skip_if_no_querytest()
  con <- params_con()
  run_mocked("SELECT a FROM t WHERE a = %(x)s", m, "postgres", connection = con, params = list(x = 7L))
  call <- con@log$calls[[1]]
  # Untranslated on any other connection: the placeholder as written.
  expect_match(call$sql, "%(x)s", fixed = TRUE)
  expect_identical(call$args$params, list(x = 7L))
  run_mocked("SELECT a FROM t", m, "postgres", connection = con)
  expect_false("params" %in% names(con@log$calls[[2]]$args))
})

test_that("params pass through expect_query_result()", {
  skip_if_no_querytest()
  expect_query_result("SELECT s FROM t WHERE a = %s", m, data.frame(s = "x"), "postgres",
                      params = list(3L))
})

test_that("a Postgres integer division by a parameter is a translation gap", {
  skip_if_no_querytest()
  # querytest-py's main branch, after 0.2.0, repeats a divisor to guard
  # against division by zero, which asks for a positional parameter twice.
  # querytest-py is fixing that; until it does, this test cannot pass with
  # such a version, and skips there only. Remove the skip once no released
  # querytest-py repeats a parameter.
  rendered <- to_sql(analyze("SELECT a / %s AS r FROM t", m, "postgres"), "duckdb")
  skip_if(
    lengths(regmatches(rendered, gregexpr("?", rendered, fixed = TRUE))) > 1L,
    "this querytest-py repeats a parameter in a divisor (fix pending in querytest-py)"
  )
  # The parameter's type is unknown when the query is translated, so `/`
  # cannot be proven integer division, and DuckDB divides as it does.
  w <- expect_warning(
    out <- run_mocked("SELECT a / %s AS r FROM t ORDER BY a", m, "postgres", params = list(2L)),
    class = "querytest_translation_gap_warning"
  )
  expect_match(w$gaps, "integer division not provably faithful", fixed = TRUE)
  expect_equal(out$r, c(1.5, 3.5))
})

test_that("params must be values to bind", {
  for (bad in list(function() 1, matrix(1:4, 2), quote(x))) {
    err <- expect_error(
      run_mocked("SELECT 1", list(), "duckdb", params = bad),
      "`params` must be NULL, a list or an atomic vector",
      class = "querytest_invalid_argument_error"
    )
    expect_equal(err$argument, "params")
  }
})
