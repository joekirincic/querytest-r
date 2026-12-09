# Argument validation that R can do better than Python: dialect names
# (querytest-r#34) and `con`. Dialect names are checked against the installed
# sqlglot's own list, fetched once per session, so the list never drifts.

# Names people reach for that sqlglot spells differently. Suggestions only:
# querytest never rewrites the dialect you passed.
dialect_aliases <- c(
  postgresql = "postgres",
  pg = "postgres",
  sqlserver = "tsql",
  mssql = "tsql"
)

# A dialect may carry sqlglot dialect settings after a comma, as in
# "duckdb, normalization_strategy = case_sensitive". Its name is the part
# before the comma; sqlglot looks the dialect up by exactly that (each name
# is one dialect class), so two dialects with the same name are the same
# dialect, whatever their settings.
dialect_name <- function(x) {
  trimws(sub(",.*$", "", x))
}

# Only the name is checked here, and sqlglot validates the settings.
check_dialect <- function(x, arg, valid, call = NULL) {
  name <- dialect_name(x)
  if (name %in% valid) {
    return(invisible(x))
  }
  # A known alias or a case slip is the answer; edit distance is a fallback.
  near <- c(
    unname(dialect_aliases[tolower(name)]),
    valid[tolower(valid) == tolower(name)]
  )
  near <- unique(near[!is.na(near) & near %in% valid])
  if (length(near) == 0L) {
    near <- suggest(name, valid, max_dist = 2L)
  }
  qt_abort(
    "querytest_invalid_argument_error",
    paste0(
      "`", arg, "` is \"", x, "\", which is not a sqlglot dialect.",
      if (length(near)) {
        paste0(" Did you mean ", paste0("\"", near, "\"", collapse = " or "), "?")
      },
      " See `?render_mocked` for the valid names."
    ),
    call = call,
    argument = arg,
    dialect = x
  )
}

check_dialects <- function(source_dialect, target_dialect = NULL, call = NULL) {
  valid <- sqlglot_dialects(call)
  check_dialect(source_dialect, "source_dialect", valid, call)
  if (!is.null(target_dialect)) {
    check_dialect(target_dialect, "target_dialect", valid, call)
  }
  invisible(TRUE)
}

check_con <- function(con, call = NULL) {
  if (is.null(con)) {
    return(invisible(con))
  }
  if (!inherits(con, "DBIConnection")) {
    qt_abort(
      "querytest_invalid_argument_error",
      paste0(
        "`con` must be a DBI connection (a `DBIConnection`, e.g. from ",
        "`DBI::dbConnect()`) or NULL, not ", describe_obj(con), "."
      ),
      call = call,
      argument = "con"
    )
  }
  if (!DBI::dbIsValid(con)) {
    qt_abort(
      "querytest_invalid_argument_error",
      "`con` is no longer valid: it has been disconnected.",
      call = call,
      argument = "con"
    )
  }
  invisible(con)
}
