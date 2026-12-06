# Python environment discovery, installation, and the single choke point
# through which every call crosses the bridge (querytest-r#10, #9).
#
# Load-time rule: nothing here runs when the package loads. Python is located
# and initialized lazily on the first call that needs it, and only from an
# environment that already exists — so `R CMD check` on a machine without one
# never reaches an install path.

the <- new.env(parent = emptyenv())

# The version of the Python package that install_querytest() installs from
# PyPI, and that this version of the R package is tested against. The
# supported range is derived from it (R/version.R): >= it, < the next minor.
#
# To develop against an unreleased querytest-py, build the environment with
# install_querytest() and then put your copy over it:
#   reticulate::virtualenv_install("r-querytest", "/path/to/querytest-py")
querytest_py_package <- "querytest"
querytest_py_version <- "0.2.0"
querytest_python_floor <- ">=3.12"

querytest_envname <- function() {
  getOption("querytest.envname", "r-querytest")
}

#' Install the querytest Python package
#'
#' Creates a Python virtual environment and installs the querytest Python
#' package into it, from [PyPI](https://pypi.org/project/querytest/). Run this
#' once per machine; the R package finds the environment by name in later
#' sessions.
#'
#' The environment holds the Python package, sqlglot and numpy. It does not
#' hold Python's DuckDB: queries run in R, through the DuckDB R package.
#'
#' querytest requires Python 3.12 or later. If no usable one is found
#' and [uv](https://docs.astral.sh/uv/) is on the `PATH`, `install_querytest()`
#' asks uv to download one (about 100 MB, a few seconds). Otherwise it stops
#' and tells you how to get one.
#'
#' @section Versions:
#' Each version of the R package is tested against one version of the Python
#' package, the default `version`, and supports it up to the next minor release:
#' for version 0.2.0, versions 0.2.0 up to (not including) 0.3.0. The
#' first call that needs Python checks the installed version. An older one is
#' a `querytest_python_version_error`; a newer one, a
#' `querytest_python_version_warning`. Either way, `force = TRUE` installs
#' the tested version.
#'
#' @param envname Name of the virtual environment, created under
#'   [reticulate::virtualenv_root()]. If you change it, also set
#'   `options(querytest.envname = )` so later sessions can find it.
#' @param version The version of the Python package to install from PyPI,
#'   such as `"0.2.0"`.
#' @param python_version Version constraint for the interpreter.
#' @param force If `TRUE`, delete and recreate an existing environment.
#' @return The path to the environment's Python, invisibly.
#' @family installation
#' @export
#' @examples
#' \dontrun{
#' install_querytest()
#' }
install_querytest <- function(envname = querytest_envname(),
                              version = querytest_py_version,
                              python_version = querytest_python_floor,
                              force = FALSE) {
  requirement <- querytest_requirement(version)
  exists <- reticulate::virtualenv_exists(envname)
  if (exists && !isTRUE(force)) {
    message(
      "Virtual environment '", envname, "' already exists. ",
      "Use `force = TRUE` to recreate it."
    )
    return(invisible(reticulate::virtualenv_python(envname)))
  }
  # Found before an existing environment is removed, so a failure here
  # leaves it in place (querytest-r#11).
  starter <- find_starter_python(python_version)
  if (exists) {
    reticulate::virtualenv_remove(envname, confirm = FALSE)
  }

  reticulate::virtualenv_create(envname, python = starter, packages = NULL)
  reticulate::virtualenv_install(
    envname,
    # numpy is not needed by querytest, but reticulate declares it as a
    # default requirement and warns every session when it is missing.
    packages = c("numpy", requirement)
  )

  if (reticulate::py_available(initialize = FALSE)) {
    message(
      "Python is already initialized in this session; restart R to use the ",
      "new environment."
    )
  }
  message("querytest installed into virtual environment '", envname, "'.")
  invisible(reticulate::virtualenv_python(envname))
}

# The pip requirement for one version of the Python package: "querytest==0.2.0".
querytest_requirement <- function(version, call = NULL) {
  ok <- is.character(version) && length(version) == 1L && !is.na(version) &&
    grepl("^[0-9]+(\\.[0-9A-Za-z]+)*$", version)
  if (!ok) {
    qt_abort(
      "querytest_invalid_argument_error",
      paste0(
        "`version` must be a single version number of the querytest Python ",
        "package, such as \"", querytest_py_version, "\"."
      ),
      call = call,
      argument = "version"
    )
  }
  paste0(querytest_py_package, "==", version)
}

find_starter_python <- function(python_version) {
  # reticulate picks these by version alone. A Linux distribution's own Python
  # is often new enough but lacks pip, venv or libpython, so try each one.
  candidates <- reticulate::virtualenv_starter(python_version, all = TRUE)$path
  starter <- Find(can_create_virtualenv, candidates)
  if (!is.null(starter)) {
    return(starter)
  }
  uv <- find_uv()
  have_uv <- nzchar(uv)
  if (have_uv) {
    # uv is asked for the interpreter's path directly. reticulate only finds
    # the Pythons uv manages from version 1.44.0.
    starter <- uv_find_python(uv, python_version)
    if (is.null(starter)) {
      version <- sub("^[<>=~!]+", "", python_version)
      message("No usable Python ", python_version, " found; installing ", version, " with uv.")
      if (uv_install_python(uv, version)) {
        starter <- uv_find_python(uv, python_version)
      }
    }
  }
  if (is.null(starter)) {
    qt_abort(
      "querytest_not_installed_error",
      paste0(
        "querytest needs Python ", python_version, ", and ",
        if (length(candidates)) {
          paste0(
            "reticulate cannot create a virtual environment with the one found (",
            paste(candidates, collapse = ", "), "). "
          )
        } else {
          "none was found. "
        },
        if (have_uv) {
          "uv could not install one either (see its output above). Install "
        } else {
          paste0(
            "Either install uv (https://docs.astral.sh/uv/) and rerun ",
            "`install_querytest()`, or install "
          )
        },
        "Python yourself, e.g. `reticulate::install_python(\"3.14\")`."
      )
    )
  }
  starter
}

# Whether reticulate can create a virtual environment with this Python, found
# out by creating one. reticulate's own check is not exported.
can_create_virtualenv <- function(python) {
  trial <- tempfile("querytest-venv-")
  on.exit(unlink(trial, recursive = TRUE))
  tryCatch(
    {
      utils::capture.output(suppressWarnings(suppressMessages(
        reticulate::virtualenv_create(trial, python = python, packages = FALSE)
      )))
      TRUE
    },
    error = function(e) FALSE
  )
}

find_uv <- function() unname(Sys.which("uv"))

uv_install_python <- function(uv, version) {
  identical(system2(uv, c("python", "install", version)), 0L)
}

# The path of a usable Python that uv knows of and that satisfies
# `python_version`, or NULL. `--system` leaves out virtual environments, such
# as a project's `.venv` in the working directory.
uv_find_python <- function(uv, python_version) {
  out <- tryCatch(
    suppressWarnings(system2(
      uv,
      c("python", "find", "--system", shQuote(python_version)),
      stdout = TRUE,
      stderr = FALSE
    )),
    error = function(e) character()
  )
  if (!is.null(attr(out, "status")) || length(out) == 0L) {
    return(NULL)
  }
  path <- trimws(out[[length(out)]])
  if (nzchar(path) && file.exists(path) && can_create_virtualenv(path)) path else NULL
}

#' Is querytest's Python side available?
#'
#' Returns `TRUE` if the querytest Python package can be used in this session,
#' `FALSE` otherwise. It never installs anything and never errors, so it is
#' safe in `@examplesIf`, `testthat::skip_if_not()`, and your own tests.
#'
#' Python is looked for, in order: an already-initialized Python; the
#' `RETICULATE_PYTHON` environment variable; the virtual environment
#' [install_querytest()] creates. If none applies it returns `FALSE` without
#' starting Python.
#'
#' @return A single logical.
#' @family installation
#' @export
#' @examples
#' querytest_available()
querytest_available <- function() {
  tryCatch(
    {
      if (!reticulate::py_available(initialize = FALSE) && !configure_python()) {
        return(FALSE)
      }
      reticulate::py_module_available("querytest")
    },
    error = function(e) FALSE
  )
}

# Point reticulate at an existing environment, without installing anything.
# Returns FALSE if there is nothing to point at.
configure_python <- function() {
  if (nzchar(Sys.getenv("RETICULATE_PYTHON"))) {
    return(TRUE)
  }
  envname <- querytest_envname()
  if (reticulate::virtualenv_exists(envname)) {
    reticulate::use_virtualenv(envname, required = TRUE)
    return(TRUE)
  }
  FALSE
}

bridge <- function(call = NULL) {
  if (!is.null(the$bridge)) {
    return(the$bridge)
  }
  if (!querytest_available()) {
    qt_abort(
      "querytest_not_installed_error",
      paste0(
        "The querytest Python package is not available. ",
        "Run `querytest::install_querytest()` once, then restart R."
      ),
      call = call
    )
  }
  check_querytest_version(installed_querytest_version(), call = call)
  the$bridge <- reticulate::import_from_path(
    "querytest_bridge",
    path = system.file("python", package = "querytest"),
    convert = TRUE
  )
  the$bridge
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

resolve_type_names <- function(schemas, dialect, call = NULL) {
  types <- unique(unlist(schemas, use.names = FALSE))
  res <- bridge(call)$resolve_types(as.list(types), dialect)
  vapply(res, isTRUE, logical(1))
}

sqlglot_type_names <- function(call = NULL) {
  if (is.null(the$type_names)) {
    the$type_names <- as.character(unlist(bridge(call)$type_names()))
  }
  the$type_names
}

sqlglot_dialects <- function(call = NULL) {
  if (is.null(the$dialects)) {
    the$dialects <- as.character(unlist(bridge(call)$dialects()))
  }
  the$dialects
}
