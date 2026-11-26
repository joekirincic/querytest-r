# Version sync with querytest-py (querytest-r#12).
#
# The pinned ref `querytest_py_ref` and its version `querytest_py_version`
# (two adjacent lines in R/python.R) are the one place to change: the ref is
# what install_querytest() installs, and the supported range is derived from
# the version, from it up to (not including) the next minor. (A ref may be a
# commit SHA, which carries no version, hence the separate constant.)
# querytest-py is 0.x, where a minor release may break the API.
#
# The check runs once per session, when the bridge first loads, and reads the
# installed version from package metadata before the bridge module is
# imported, so an incompatible install gets this message rather than an
# AttributeError from inside the bridge.

querytest_py_supported <- function(version = querytest_py_version) {
  pinned <- numeric_version(sub("^v", "", version))
  parts <- unlist(pinned)
  c(
    min = as.character(pinned),
    below = paste(parts[[1L]], parts[[2L]] + 1L, 0L, sep = ".")
  )
}

installed_querytest_version <- function() {
  reticulate::import("importlib.metadata")$version("querytest")
}

# "0.2.0rc1" and "0.1.0.dev3+g1234" compare by their release part.
release_version <- function(x) {
  numeric_version(sub("^([0-9]+(\\.[0-9]+)*).*$", "\\1", x))
}

check_querytest_version <- function(found, supported = querytest_py_supported(),
                                    call = NULL) {
  v <- release_version(found)
  range <- paste0(">= ", supported[["min"]], ", < ", supported[["below"]])
  if (v < numeric_version(supported[["min"]])) {
    qt_abort(
      "querytest_python_version_error",
      paste0(
        "The installed querytest Python package is version ", found,
        ", but this version of the R package needs ", range, ". ",
        "Run `querytest::install_querytest(force = TRUE)`, then restart R."
      ),
      call = call,
      found = found,
      supported = supported
    )
  }
  if (v >= numeric_version(supported[["below"]])) {
    qt_warn(
      "querytest_python_version_warning",
      paste0(
        "The installed querytest Python package is version ", found,
        ", newer than this version of the R package was tested with (",
        range, "). It probably works. To install the tested version, run ",
        "`querytest::install_querytest(force = TRUE)` and restart R."
      ),
      call = call,
      found = found,
      supported = supported
    )
  }
  invisible(found)
}

has_git <- function() nzchar(Sys.which("git"))

check_git <- function(call = NULL) {
  if (!has_git()) {
    qt_abort(
      "querytest_not_installed_error",
      paste0(
        "`install_querytest()` installs the querytest Python package from ",
        "GitHub, which needs git, and git was not found on the PATH. ",
        "Install git (https://git-scm.com/downloads/), restart R, and rerun ",
        "`install_querytest()`."
      ),
      call = call
    )
  }
  invisible(TRUE)
}

#' @rdname querytest_error
#' @section Version and setup errors:
#' * `querytest_python_version_error`: the installed querytest Python
#'   package is older than this version of the R package supports. Its
#'   `found` field holds the installed version and `supported` the range.
#'   Run `install_querytest(force = TRUE)`. (A newer version than tested only
#'   warns: see [querytest_warning].)
#' * `querytest_dependency_error`: an R package a function needs is not
#'   installed, such as testthat for [expect_query_result()].
NULL
