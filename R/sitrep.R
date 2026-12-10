# One call that says what a session is using (querytest-r#46, #47): which
# Python and why, and the versions of everything that changes results.
# Specific to the R wrapper: Python querytest has no bridge to report on.

#' Report querytest's set-up
#'
#' Says which Python this R session uses for querytest and why reticulate
#' chose it, whether it has the querytest Python package, and the versions
#' that decide what a query rewrites to and returns: the querytest Python
#' package (beside the range this version of the R package supports),
#' sqlglot, which does querytest's parsing and translation, and the duckdb R
#' package with its DuckDB engine. Include it in a bug report, and check it
#' first when querytest says its Python side is not available.
#'
#' Like [querytest_available()], it starts Python if Python is not running
#' yet, except under `R CMD check` as CRAN runs it. It installs nothing
#' beyond what any first call would.
#'
#' @return A `querytest_sitrep` object: a list of the fields it reports,
#'   which prints as the report.
#' @export
#' @examples
#' querytest_sitrep()
querytest_sitrep <- function() {
  available <- querytest_available()
  config <- if (reticulate::py_available()) reticulate::py_config()
  versions <- c(querytest = NA_character_, sqlglot = NA_character_)
  if (!is.null(config)) {
    metadata <- tryCatch(reticulate::import("importlib.metadata"), error = function(e) NULL)
    for (pkg in names(versions)) {
      versions[[pkg]] <- tryCatch(metadata$version(pkg), error = function(e) NA_character_)
    }
  }
  supported <- querytest_py_supported()
  structure(
    list(
      r_package = as.character(utils::packageVersion("querytest")),
      available = available,
      python = if (is.null(config)) NA_character_ else config$python,
      python_version = if (is.null(config)) NA_character_ else as.character(config$version),
      chosen_by = python_chosen_by(config),
      reticulate_python = Sys.getenv("RETICULATE_PYTHON"),
      requirement = querytest_requirement(),
      querytest_py = unname(versions[["querytest"]]),
      querytest_py_supported = paste0(">= ", supported[["min"]], ", < ", supported[["below"]]),
      sqlglot = unname(versions[["sqlglot"]]),
      duckdb = as.character(utils::packageVersion("duckdb")),
      duckdb_engine = duckdb_engine_version()
    ),
    class = "querytest_sitrep"
  )
}

# Why reticulate uses this Python, in the words py_config() gives.
python_chosen_by <- function(config) {
  if (is.null(config)) {
    return(NA_character_)
  }
  if (isTRUE(config$ephemeral)) {
    return("reticulate's managed environment, from querytest's requirements")
  }
  if (!is.null(config$forced)) {
    return(as.character(config$forced))
  }
  "reticulate's search for a Python"
}

duckdb_engine_version <- function() {
  tryCatch(
    {
      con <- DBI::dbConnect(default_duckdb_driver())
      on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
      DBI::dbGetQuery(con, "SELECT library_version FROM pragma_version()")[[1L]]
    },
    error = function(e) NA_character_
  )
}

#' @export
format.querytest_sitrep <- function(x, ...) {
  or <- function(v, none) if (is.na(v) || !nzchar(v)) none else v
  c(
    paste0("querytest ", x$r_package),
    paste0(
      "Python side:         ",
      if (x$available) "available" else "NOT available (see `?querytest_available`)"
    ),
    paste0(
      "Python:              ",
      or(x$python, "(not started)"),
      if (!is.na(x$python_version)) paste0(" (", x$python_version, ")")
    ),
    paste0("  chosen by:         ", or(x$chosen_by, "-")),
    paste0("  RETICULATE_PYTHON: ", or(x$reticulate_python, "(unset)")),
    paste0("  querytest needs:   ", x$requirement),
    paste0(
      "querytest (Python):  ", or(x$querytest_py, "(not available)"),
      "; this R package supports ", x$querytest_py_supported
    ),
    paste0("sqlglot:             ", or(x$sqlglot, "(not available)")),
    paste0("duckdb (R package):  ", x$duckdb, ", DuckDB ", or(x$duckdb_engine, "?"))
  )
}

#' @export
print.querytest_sitrep <- function(x, ...) {
  writeLines(format(x, ...))
  invisible(x)
}
