# Version sync with querytest-py (querytest-r#12).
#
# `querytest_py_version` (in R/python.R) is the one place to change: it is the
# oldest version the package asks reticulate for, and the range it was tested
# with is derived from it, from it up to (not including) the next minor.
# querytest-py is 0.x, where a minor release may break the API.
#
# The check runs once per session, when the bridge first loads, and reads the
# installed version from package metadata before the bridge module is
# imported, so an incompatible install gets this message rather than an
# AttributeError from inside the bridge. An older version can only come from a
# Python the user manages: reticulate's own meets the requirement.

# The version check cannot see everything: a querytest built from source
# before a release can already carry its number, and a later release only
# warns. If the installed one turns out to lack a function the bridge needs,
# the bridge says so (`UnsupportedQuerytest`), and abort_from_python() signals
# it as unsupported_querytest() rather than as an ImportError from Python.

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

supported_range <- function(supported) {
  paste0(">= ", supported[["min"]], ", < ", supported[["below"]])
}

# `problem` completes "The installed querytest ... cannot be used: ".
unsupported_querytest <- function(problem, found = installed_querytest_version(),
                                  supported = querytest_py_supported(), call = NULL) {
  newer <- release_version(found) >= numeric_version(supported[["below"]])
  qt_abort(
    "querytest_python_version_error",
    paste0(
      "The installed querytest Python package, version ", found, ", cannot be ",
      "used with this version of the R package: ", problem, ". The R ",
      "package needs querytest ", supported_range(supported), ". ",
      if (newer) {
        paste0(
          "Restart R and first run `reticulate::py_require(\"querytest<",
          supported[["below"]], "\")`, or, in a Python you manage, install ",
          "such a version."
        )
      } else {
        paste0(
          "This one may have been built from source before the release. Run ",
          "`reticulate::py_install(\"", querytest_requirement(),
          "\")`, then restart R."
        )
      }
    ),
    call = call,
    found = found,
    supported = supported
  )
}

check_querytest_version <- function(found, supported = querytest_py_supported(),
                                    call = NULL) {
  v <- release_version(found)
  range <- supported_range(supported)
  if (v < numeric_version(supported[["min"]])) {
    qt_abort(
      "querytest_python_version_error",
      paste0(
        "The installed querytest Python package is version ", found,
        ", but this version of the R package needs ", range, ". ",
        "Run `reticulate::py_install(\"", querytest_requirement(),
        "\")`, then restart R."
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
        range, "). It probably works. To use a tested version, restart R and ",
        "first run `reticulate::py_require(\"querytest<", supported[["below"]],
        "\")`."
      ),
      call = call,
      found = found,
      supported = supported
    )
  }
  invisible(found)
}
