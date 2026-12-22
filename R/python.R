# Python requirements and the single choke point through which every call
# crosses the bridge (querytest-r#10, #9).
#
# This follows reticulate's advice for packages:
# https://rstudio.github.io/reticulate/articles/package.html. Loading the
# package declares what it needs and sets up a delayed import of the module.
# reticulate finds or builds a Python that has it when Python first starts,
# which is on the first call that needs it.

the <- new.env(parent = emptyenv())

# The oldest version of the Python package this version of the R package works
# with, and the one place to change it. The range it was tested with is derived
# from it (R/version.R): >= it, < the next minor.
#
# To develop against an unreleased querytest-py, add your copy to the
# requirements before Python starts:
#   reticulate::py_require("querytest @ /path/to/querytest-py")
querytest_py_version <- "0.4.0"
querytest_python_floor <- "3.12"

# No upper bound: reticulate asks packages not to set one, because every
# package's requirements have to be met by one environment.
querytest_requirement <- function() paste0("querytest>=", querytest_py_version)

.onLoad <- function(libname, pkgname) {
  reticulate::py_require(
    querytest_requirement(),
    python_version = paste0(">=", querytest_python_floor)
  )
  # The module is imported when it is first used. `on_error` passes on
  # reticulate's original error, which says why, so bridge() can explain it.
  # If Python is already running, import() imports now instead, and a Python
  # without querytest must not stop library(querytest) from working: warn,
  # and let the first call try again and explain.
  tryCatch(
    the$querytest <- reticulate::import(
      "querytest",
      delay_load = list(on_error = function(e) stop(e))
    ),
    error = function(e) {
      qt_warn(
        "querytest_not_installed_warning",
        python_unavailable_message(
          conditionMessage(e),
          if (reticulate::py_available()) reticulate::py_config()
        )
      )
    }
  )
}

#' Is querytest's Python side available?
#'
#' Returns `TRUE` if the querytest Python package can be used in this session,
#' `FALSE` otherwise. It never errors, so it is safe in `@examplesIf`,
#' `testthat::skip_if_not()`, and your own tests.
#'
#' Finding out starts Python, so the first call can take as long as the first
#' call to any other querytest function. The exception is `R CMD check` as CRAN
#' runs it (without the environment variable `NOT_CRAN=true`): unless Python is
#' already running the answer there is `FALSE`, so that checking a package that
#' uses querytest downloads nothing.
#'
#' @section Where Python comes from:
#' There is nothing to install. Loading querytest tells reticulate which Python
#' packages it needs, with [reticulate::py_require()], and the first call that
#' needs Python makes reticulate build an environment that has them. The first
#' time, it downloads them, and Python 3.12 or later and
#' [uv](https://docs.astral.sh/uv/) if you don't have them. After that they are
#' cached.
#'
#' reticulate does this only if you have not chosen a Python yourself. A Python
#' set with `RETICULATE_PYTHON` or [reticulate::use_virtualenv()], an activated
#' virtual environment, a `.venv` in the working directory, and an environment
#' named `r-querytest` or `r-reticulate` all come first: see reticulate's
#' [order of discovery](https://rstudio.github.io/reticulate/articles/versions.html#order-of-discovery).
#' If querytest is not in the one found, you can either:
#'
#' * ignore it and let reticulate build an environment: run
#'   `Sys.setenv(RETICULATE_PYTHON = "managed")` at the start of the R session,
#'   or put `RETICULATE_PYTHON=managed` in your `.Renviron`; or
#' * install querytest in it: `reticulate::py_install("querytest>=0.4.0")`.
#'
#' @section Offline and locked-down machines:
#' The first call needs the network, on Windows, macOS and Linux alike: uv,
#' and Python 3.12 or later where there is none, come from Astral's servers
#' (see uv's documentation), and the Python packages from PyPI (`pypi.org`,
#' `files.pythonhosted.org`). Later calls use the cache and need none of them.
#' Where these hosts are blocked, the first call fails with a
#' `querytest_not_installed_error` that says reticulate could not start
#' Python. Two ways round it:
#'
#' * Point uv at your organisation's package mirror before Python starts, e.g.
#'   `Sys.setenv(UV_INDEX_URL = "https://pypi.example.com/simple")`, so the
#'   packages come from there; uv itself and Python still have to come from
#'   somewhere, or be installed already.
#' * Install querytest (`pip install "querytest>=0.4.0"`) into a Python 3.12
#'   or later you already have, from wherever you get Python packages, and
#'   point `RETICULATE_PYTHON` at that Python.
#'
#' DuckDB also downloads extensions on first use, from
#' `extensions.duckdb.org`: `icu` for time zones and `current_date`, `json`
#' for JSON. A query that needs one fails where that host is blocked, unless
#' the extension is already installed (see `?duckdb::duckdb_storage`).
#'
#' @section Versions:
#' Each version of the R package needs a minimum version of the Python package
#' and is tested with it and later versions up to the next minor release: for
#' 0.4.0, versions 0.4.0 up to (not including) 0.5.0. The first call that needs
#' Python checks the version in use, which `querytest_available()` does not.
#' An older one, or one that lacks a function the R package needs, is a
#' `querytest_python_version_error`; a newer one, a
#' `querytest_python_version_warning`.
#'
#' sqlglot, which does querytest's parsing and translation, can change
#' results as well as formatting from one version to the next, and querytest
#' asks only for a minimum, so two machines that set Python up months apart
#' can differ. To hold it still for a project or in CI, ask reticulate for
#' an exact version before Python starts, for example at the top of your
#' project's `tests/testthat/setup.R`:
#' `reticulate::py_require("sqlglot==30.39.0")` (that is reticulate's managed
#' environment; in a Python you chose, install that version into it).
#' [querytest_sitrep()] shows the versions in use.
#'
#' @return A single logical.
#' @export
#' @examples
#' querytest_available()
querytest_available <- function() {
  if (checking_as_cran() && !reticulate::py_available()) {
    return(FALSE)
  }
  tryCatch(
    {
      import_querytest()
      TRUE
    },
    error = function(e) FALSE
  )
}

checking_as_cran <- function() {
  nzchar(Sys.getenv("_R_CHECK_PACKAGE_NAME_")) &&
    !identical(tolower(Sys.getenv("NOT_CRAN")), "true")
}

# Import the Python package, which starts Python if it is not running.
#
# reticulate tries each Python it finds until one works, and prints the error
# of each that does not, even when a later one does. A leftover `r-reticulate`
# environment is enough to print "Error in python_config_impl(python)" above a
# correct result. So hold that output back, and show it only if none works.
# reticulate prints it with try(), whose output the option redirects.
import_querytest <- function() {
  held <- file(open = "w+")
  old <- options(try.outFile = held)
  on.exit({
    options(old)
    close(held)
  })
  tryCatch(
    querytest_module(),
    error = function(e) {
      writeLines(readLines(held), stderr())
      stop(e)
    }
  )
}

# The module .onLoad() set up, imported now if it was delayed: using it is
# what imports it. If .onLoad() could not import it, because Python was
# already running without it, try again: it may have been installed since.
querytest_module <- function() {
  module <- the$querytest
  if (is.null(module)) {
    module <- reticulate::import("querytest")
  }
  reticulate::py_get_attr(module, "__name__")
  module
}

bridge <- function(call = NULL) {
  if (!is.null(the$bridge)) {
    return(the$bridge)
  }
  tryCatch(
    import_querytest(),
    error = function(e) {
      config <- if (reticulate::py_available()) reticulate::py_config()
      qt_abort(
        "querytest_not_installed_error",
        python_unavailable_message(conditionMessage(e), config),
        call = call,
        parent = e
      )
    }
  )
  check_querytest_version(installed_querytest_version(), call = call)
  the$bridge <- reticulate::import_from_path(
    "querytest_bridge",
    path = system.file("python", package = "querytest"),
    convert = TRUE
  )
  the$bridge
}

# What went wrong and what to do about it, which depends on who chose Python.
# `config` is reticulate::py_config(), or NULL if Python did not start.
python_unavailable_message <- function(reason, config = NULL) {
  reason <- strsplit(reason, "\n", fixed = TRUE)[[1L]][[1L]]
  if (is.null(config)) {
    return(paste0(
      "reticulate could not start Python for querytest: ", reason, "\n",
      "The first use downloads what it needs, so check your internet ",
      "connection and any output above. See `?querytest_available`."
    ))
  }
  if (isTRUE(config$ephemeral)) {
    return(paste0(
      "The querytest Python package could not be added to the Python that is ",
      "already running: ", reason, "\n",
      "Restart R and run `library(querytest)` before anything uses Python."
    ))
  }
  paste0(
    "The querytest Python package could not be loaded from the Python that ",
    "reticulate is using: ", reason, "\n",
    "* Python: ", config$python,
    if (!is.null(config$forced)) paste0(" (chosen by ", config$forced, ")"), "\n",
    "* To let reticulate set up Python instead, restart R and first run ",
    "`Sys.setenv(RETICULATE_PYTHON = \"managed\")`.\n",
    "* To keep this Python, which must be ", querytest_python_floor,
    " or later, run `reticulate::py_install(\"", querytest_requirement(), "\")`."
  )
}

# The single choke point: every Python call goes through here, so every
# Python failure becomes a classed R condition and no Python object escapes.
# Translation gaps, sqlglot's included, arrive inside the value (#37), and
# querytest's Python warnings beside it, to be signalled as R warnings (#41).
bridge_call <- function(fn, ..., call = NULL) {
  result <- bridge(call)[[fn]](...)
  if (!isTRUE(result$ok)) {
    abort_from_python(result, call = call)
  }
  signal_python_warnings(result$warnings, call = call)
  result$value
}

resolve_type_names <- function(mock_types, dialect, call = NULL) {
  types <- unique(unlist(mock_types, use.names = FALSE))
  # querytest_type() names are checked against the type names, not parsed.
  types <- types[!is_type_marker(types)]
  if (length(types) == 0L) {
    return(logical())
  }
  res <- bridge(call)$resolve_types(as.list(types), dialect)
  vapply(res, isTRUE, logical(1))
}

sqlglot_type_names <- function(call = NULL) {
  if (is.null(the$type_names)) {
    the$type_names <- as.character(unlist(bridge(call)$type_names()))
  }
  the$type_names
}

# The parser's complaint about a dialect's settings, or NULL.
dialect_settings_error <- function(x, call = NULL) {
  out <- bridge(call)$dialect_error(x)
  if (is.null(out)) NULL else as.character(out)
}

sqlglot_dialects <- function(call = NULL) {
  if (is.null(the$dialects)) {
    the$dialects <- as.character(unlist(bridge(call)$dialects()))
  }
  the$dialects
}
