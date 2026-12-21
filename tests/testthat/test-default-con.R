# The default connection is quiet and leaves the home directory alone
# (querytest-r#44).
#
# duckdb 1.5.5 and later print a storage notice from `duckdb()`, and in an
# interactive session ask whether to create `~/.duckdb` (1.5.4.3 prints a
# shorter notice). Both are throttled per session, so they can only be
# observed reliably in a fresh R process. Each scenario therefore runs in its
# own `Rscript`, with a throwaway home directory. The driver code is sent
# across as source, so this works the same under `devtools::test()` and
# `R CMD check`.

run_fresh_duckdb <- function(driver, home, setup = "", interactive = FALSE) {
  # system2() ignores `env` on Windows, so the subprocess would see the real
  # home directory.
  skip_on_os("windows")
  script <- tempfile(fileext = ".R")
  out <- tempfile()
  on.exit(unlink(c(script, out)), add = TRUE)
  writeLines(c(
    if (interactive) "options(rlang_interactive = TRUE)",
    setup,
    paste0("driver <- ", paste(deparse(driver), collapse = "\n")),
    "messages <- character()",
    "con <- withCallingHandlers(DBI::dbConnect(driver()), message = function(m) {",
    "  messages <<- c(messages, conditionMessage(m))",
    "  invokeRestart('muffleMessage')",
    "})",
    "ext <- DBI::dbGetQuery(con, \"SELECT current_setting('extension_directory') AS d\")$d",
    "DBI::dbDisconnect(con, shutdown = TRUE)",
    # What a plain duckdb() says afterwards in the same session.
    "cat('<<later>>\\n')",
    "later <- character()",
    "con <- withCallingHandlers(DBI::dbConnect(duckdb::duckdb()), message = function(m) {",
    "  later <<- c(later, conditionMessage(m))",
    "  invokeRestart('muffleMessage')",
    "})",
    "DBI::dbDisconnect(con, shutdown = TRUE)",
    sprintf(
      "saveRDS(list(messages = messages, later = later, extension_directory = ext), %s)",
      deparse(out)
    )
  ), script)
  env <- c(
    paste0("HOME=", home),
    paste0("USERPROFILE=", home),
    paste0("R_LIBS=", paste(.libPaths(), collapse = .Platform$path.sep)),
    # testthat sets this, and duckdb then treats the session as
    # non-interactive whatever `rlang_interactive` says.
    "TESTTHAT=false"
  )
  stdout <- suppressWarnings(system2(
    file.path(R.home("bin"), "Rscript"), c("--vanilla", shQuote(script)),
    env = env, stdout = TRUE, stderr = TRUE, stdin = ""
  ))
  if (!file.exists(out)) {
    stop("The R subprocess failed:\n", paste(stdout, collapse = "\n"))
  }
  # The output up to the marker is from `driver`; the rest is from the plain
  # duckdb() that follows it.
  first <- seq_len(match(TRUE, grepl("<<later>>", stdout, fixed = TRUE)) - 1L)
  c(readRDS(out), list(stdout = stdout[first]))
}

plain_duckdb_driver <- function() duckdb::duckdb()

# The output of a plain `duckdb()` in the same set-up: proof that this duckdb
# would have printed or prompted, so that silence from querytest means
# something. On a duckdb that never does, the test cannot fail, so it skips.
expect_duckdb_would_talk <- function(home, setup = "", interactive = FALSE) {
  control <- run_fresh_duckdb(plain_duckdb_driver, home, setup, interactive)
  noisy <- length(control$messages) > 0L ||
    any(grepl("duckdb: create", control$stdout, fixed = TRUE))
  skip_if_not(
    noisy,
    paste("duckdb", utils::packageVersion("duckdb"), "prints no storage notice here")
  )
  unlink(file.path(home, ".duckdb"), recursive = TRUE)
  control
}

test_that("the default connection prints no storage notice and creates no ~/.duckdb", {
  skip_on_cran()
  home <- withr::local_tempdir()
  control <- expect_duckdb_would_talk(home)

  quiet <- run_fresh_duckdb(default_duckdb_driver, home)
  expect_equal(quiet$messages, character())
  expect_false(dir.exists(file.path(home, ".duckdb")))
  # Extensions go where a plain duckdb() puts them.
  expect_equal(basename(quiet$extension_directory), "extensions")
  expect_false(startsWith(quiet$extension_directory, home))
  # duckdb still speaks to the user's own connections.
  expect_equal(length(quiet$later), length(control$messages))
})

test_that("the default connection does not ask to create ~/.duckdb interactively", {
  skip_on_cran()
  home <- withr::local_tempdir()
  control <- expect_duckdb_would_talk(home, interactive = TRUE)

  quiet <- run_fresh_duckdb(default_duckdb_driver, home, interactive = TRUE)
  expect_equal(quiet$messages, character())
  expect_false(any(grepl("duckdb: create", quiet$stdout, fixed = TRUE)))
  expect_false(dir.exists(file.path(home, ".duckdb")))
})

test_that("an existing ~/.duckdb still holds the default connection's extensions", {
  skip_on_cran()
  # Earlier versions do not look at ~/.duckdb.
  skip_if(utils::packageVersion("duckdb") < "1.5.5")
  home <- withr::local_tempdir()
  dir.create(file.path(home, ".duckdb"))
  control <- run_fresh_duckdb(plain_duckdb_driver, home)

  quiet <- run_fresh_duckdb(default_duckdb_driver, home)
  expect_equal(quiet$messages, character())
  expect_equal(
    normalizePath(quiet$extension_directory, mustWork = FALSE),
    normalizePath(control$extension_directory, mustWork = FALSE)
  )
  expect_equal(
    normalizePath(dirname(quiet$extension_directory)),
    normalizePath(file.path(home, ".duckdb"))
  )
})

test_that("a duckdb.home the user chose is still honoured by the default connection", {
  skip_on_cran()
  # The duckdb.home option arrived in 1.5.5.
  skip_if(utils::packageVersion("duckdb") < "1.5.5")
  home <- withr::local_tempdir()
  chosen <- withr::local_tempdir()
  setup <- sprintf("options(duckdb.home = %s)", deparse(chosen))

  quiet <- run_fresh_duckdb(default_duckdb_driver, home, setup)
  expect_equal(quiet$messages, character())
  expect_equal(
    normalizePath(dirname(quiet$extension_directory), mustWork = FALSE),
    normalizePath(chosen)
  )
  expect_false(dir.exists(file.path(home, ".duckdb")))
})

# The default connection runs in UTC wherever ICU is involved, as Python
# querytest's does (querytest-r#58). R's duckdb does not bundle ICU, so the
# tests that need it install it into a fresh extension directory, and skip
# where it cannot be downloaded.

# A fresh, empty DuckDB home for the rest of the test: no ICU installed.
local_fresh_duckdb_home <- function(env = parent.frame()) {
  home <- withr::local_tempdir(.local_envir = env)
  withr::local_options(duckdb.home = home, .local_envir = env)
  home
}

# Count the times run_mocked() runs the query, and record ICU's state on the
# connection just before each run.
local_count_runs <- function(env = parent.frame()) {
  runs <- new.env()
  runs$icu <- list()
  real <- run_query
  local_mocked_bindings(
    run_query = function(con, ...) {
      runs$icu[[length(runs$icu) + 1L]] <- icu_state(con)
      real(con, ...)
    },
    .env = env
  )
  runs
}

# Install ICU into the current DuckDB home, or skip.
install_icu_or_skip <- function() {
  con <- DBI::dbConnect(default_duckdb_driver())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  ok <- tryCatch(
    {
      DBI::dbExecute(con, "INSTALL icu")
      TRUE
    },
    error = function(e) FALSE
  )
  skip_if_not(ok, "DuckDB's ICU extension cannot be downloaded here")
}

skip_if_icu_built_in <- function() {
  con <- DBI::dbConnect(default_duckdb_driver())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  skip_if(icu_state(con)$loaded, "this duckdb has ICU built in")
}

test_that("a query that needs no ICU runs once and loads nothing", {
  skip_if_no_querytest()
  local_fresh_duckdb_home()
  skip_if_icu_built_in()
  runs <- local_count_runs()
  expect_equal(run_mocked("SELECT 1 AS x", list(), "duckdb")$x, 1)
  expect_length(runs$icu, 1)
  expect_false(runs$icu[[1]]$loaded)
  expect_false(runs$icu[[1]]$installed)
})

test_that("an ICU that will not load leaves the zone alone", {
  skip_if_no_querytest()
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  local_mocked_bindings(icu_state = function(con) list(installed = TRUE, loaded = FALSE))
  local_mocked_bindings(dbExecute = function(...) stop("cannot load"), .package = "DBI")
  expect_false(pin_utc(con))
  # The query still runs.
  local_mocked_bindings(pin_utc = function(con) FALSE)
  expect_equal(run_mocked("SELECT 1 AS x", list(), "duckdb")$x, 1)
})

test_that("when the query loads ICU, the default connection pins UTC and runs it again", {
  skip_if_no_querytest()
  pinned <- 0L
  local_mocked_bindings(
    # ICU is not installed before the query, and loaded after it.
    pin_utc = function(con) {
      pinned <<- pinned + 1L
      pinned > 1L
    },
    icu_state = function(con) list(installed = TRUE, loaded = TRUE)
  )
  runs <- local_count_runs()
  run_mocked("SELECT 1 AS x", list(), "duckdb")
  expect_length(runs$icu, 2)
  expect_equal(pinned, 2L)
  # Pinned up front: one run.
  pinned <- 1L
  runs$icu <- list()
  run_mocked("SELECT 1 AS x", list(), "duckdb")
  expect_length(runs$icu, 1)
})

test_that("a querytest.connection factory's zone is left alone", {
  skip_if_no_querytest()
  local_mocked_bindings(pin_utc = function(con) stop("pinned a factory connection"))
  withr::local_options(querytest.connection = function() DBI::dbConnect(duckdb::duckdb()))
  runs <- local_count_runs()
  expect_equal(run_mocked("SELECT 1 AS x", list(), "duckdb")$x, 1)
  expect_length(runs$icu, 1)
})

test_that("with ICU installed, the default connection runs in UTC", {
  skip_if_no_querytest()
  local_fresh_duckdb_home()
  install_icu_or_skip()
  withr::local_envvar(TZ = "America/New_York")
  runs <- local_count_runs()
  out <- run_mocked("SELECT current_setting('TimeZone') AS tz", list(), "duckdb")
  expect_equal(out$tz, "UTC")
  expect_length(runs$icu, 1)
  # 02:00 UTC on 1 February is 21:00 on 31 January in New York: it buckets
  # on the UTC day.
  out <- run_mocked(
    "SELECT CAST(DATE_TRUNC('day', ts) AS VARCHAR) AS d FROM t",
    list(t = mock_table(
      data.frame(ts = as.POSIXct("2024-02-01 02:00:00", tz = "UTC")),
      types = list(ts = "TIMESTAMPTZ")
    )),
    "duckdb"
  )
  expect_match(out$d, "^2024-02-01")
})

test_that("a query that downloads ICU runs again in UTC", {
  skip_if_no_querytest()
  # Proof that ICU can be downloaded, in a home of its own.
  local({
    local_fresh_duckdb_home()
    install_icu_or_skip()
  })
  local_fresh_duckdb_home()
  skip_if_icu_built_in()
  withr::local_envvar(TZ = "America/New_York")
  runs <- local_count_runs()
  out <- run_mocked("SELECT current_setting('TimeZone') AS tz", list(), "duckdb")
  expect_equal(out$tz, "UTC")
  expect_length(runs$icu, 2)
  expect_false(runs$icu[[1]]$loaded)
  # ICU is installed now, so the next call pins it up front.
  runs$icu <- list()
  out <- run_mocked("SELECT current_setting('TimeZone') AS tz", list(), "duckdb")
  expect_equal(out$tz, "UTC")
  expect_length(runs$icu, 1)
})

test_that("your own connection keeps its zone", {
  skip_if_no_querytest()
  local_fresh_duckdb_home()
  install_icu_or_skip()
  con <- DBI::dbConnect(default_duckdb_driver())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbExecute(con, "SET TimeZone = 'America/New_York'")
  out <- run_mocked(
    "SELECT current_setting('TimeZone') AS tz", list(), "duckdb",
    connection = con
  )
  expect_equal(out$tz, "America/New_York")
})
