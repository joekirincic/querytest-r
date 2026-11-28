# Python environment discovery, installation, and the single choke point
# through which every call crosses the bridge (querytest-r#10, #9).
#
# Load-time rule: nothing here runs when the package loads. Python is located
# and initialized lazily on the first call that needs it, and only from an
# environment that already exists — so `R CMD check` on a machine without one
# never reaches an install path.

the <- new.env(parent = emptyenv())

querytest_py_repo <- "https://github.com/joekirincic/querytest-py"
# What install_querytest() installs, and the version it is. The supported
# range is derived from the version (R/version.R): >= it, < the next minor.
# The ref is a commit on querytest-py's `render-speed` branch. 0.2.0 is not
# yet tagged: once it is, the ref becomes "v0.2.0".
querytest_py_ref <- "66e5ae9f3984eb877ed8aa30c4483edfda0c494b"
querytest_py_version <- "0.2.0"
querytest_python_floor <- ">=3.14.3"

querytest_envname <- function() {
  getOption("querytest.envname", "r-querytest")
}

#' Install the querytest Python package
#'
#' Creates a Python virtual environment and installs the querytest Python
#' package into it, from GitHub at a pinned commit. Run this once per machine; the
#' R package finds the environment by name in later sessions.
#'
#' The environment holds the Python package, sqlglot and numpy. It does not
#' hold Python's DuckDB: queries run in R, through the DuckDB R package.
#'
#' querytest requires Python 3.14.3 or later. If no such interpreter is found
#' and [uv](https://docs.astral.sh/uv/) is on the `PATH`, `install_querytest()`
#' asks uv to download one (about 100 MB, a few seconds). Otherwise it stops
#' and tells you how to get one. Installing from GitHub also needs
#' [git](https://git-scm.com/downloads/) on the `PATH`.
#'
#' @section Versions:
#' Each version of the R package is tested against one version of the Python
#' package, the default `ref`, and supports it up to the next minor release:
#' for version 0.2.0, versions 0.2.0 up to (not including) 0.3.0. The
#' first call that needs Python checks the installed version. An older one is
#' a `querytest_python_version_error`; a newer one, a
#' `querytest_python_version_warning`. Either way, `force = TRUE` installs
#' the tested version.
#'
#' @param envname Name of the virtual environment, created under
#'   [reticulate::virtualenv_root()]. If you change it, also set
#'   `options(querytest.envname = )` so later sessions can find it.
#' @param ref The git ref (tag, branch or commit) of querytest-py to install.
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
                              ref = querytest_py_ref,
                              python_version = querytest_python_floor,
                              force = FALSE) {
  exists <- reticulate::virtualenv_exists(envname)
  if (exists && !isTRUE(force)) {
    message(
      "Virtual environment '", envname, "' already exists. ",
      "Use `force = TRUE` to recreate it."
    )
    return(invisible(reticulate::virtualenv_python(envname)))
  }
  # Checked before an existing environment is removed (querytest-r#11).
  check_git()
  if (exists) {
    reticulate::virtualenv_remove(envname, confirm = FALSE)
  }

  starter <- find_starter_python(python_version)
  reticulate::virtualenv_create(envname, python = starter, packages = NULL)
  reticulate::virtualenv_install(
    envname,
    # numpy is not needed by querytest, but reticulate declares it as a
    # default requirement and warns every session when it is missing.
    packages = c("numpy", paste0("git+", querytest_py_repo, "@", ref))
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

find_starter_python <- function(python_version) {
  starter <- reticulate::virtualenv_starter(python_version)
  if (!is.null(starter)) {
    return(starter)
  }
  uv <- Sys.which("uv")
  if (nzchar(uv)) {
    version <- sub("^[<>=~!]+", "", python_version)
    message("No Python ", python_version, " found; installing ", version, " with uv.")
    status <- system2(uv, c("python", "install", version))
    if (identical(status, 0L)) {
      starter <- reticulate::virtualenv_starter(python_version)
    }
  }
  if (is.null(starter)) {
    qt_abort(
      "querytest_not_installed_error",
      paste0(
        "querytest needs Python ", python_version, ", and none was found. ",
        "Either install uv (https://docs.astral.sh/uv/) and rerun ",
        "`install_querytest()`, or install Python yourself, e.g. ",
        "`reticulate::install_python(\"3.14\")`."
      )
    )
  }
  starter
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
