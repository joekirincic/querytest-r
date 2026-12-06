# Version sync with querytest-py (querytest-r#12).
#
# The pinned version `querytest_py_version` (in R/python.R) is the one place
# to change: it is what install_querytest() installs from PyPI, and the
# supported range is derived from it, from it up to (not including) the next
# minor. querytest-py is 0.x, where a minor release may break the API.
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
