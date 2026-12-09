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
