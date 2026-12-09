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

# Arguments after `source_dialect` (after `select_cte` in to_sql()) are
# named-only, as they are keyword-only in Python querytest: the functions put
# `...` there and call this, so an old positional call fails here instead of
# shifting into the wrong argument. The dots are read with substitute(),
# never evaluated.
removed_arguments <- list(
  render_mocked = c(
    target_dialect = paste0(
      "`render_mocked()` no longer takes `target_dialect`: it renders the ",
      "query in `source_dialect`. For the rewritten query in another ",
      "dialect, use `to_sql(analyze(sql, mocks, source_dialect), \"duckdb\")`."
    ),
    strict_translation = paste0(
      "`render_mocked()` no longer takes `strict_translation`: it renders the ",
      "query in `source_dialect`, which has no translation gaps. ",
      "`run_mocked()` still takes it."
    )
  ),
  run_mocked = c(
    target_dialect = paste0(
      "`run_mocked()` no longer takes `target_dialect`: it renders the query ",
      "for the database it runs on, DuckDB with no `con`, SQLite for a SQLite ",
      "`con`, and `source_dialect` for any other. See `?run_mocked`."
    )
  )
)

check_named_only <- function(..., fn, after, call = NULL) {
  dots <- as.list(substitute(list(...)))[-1L]
  if (length(dots) == 0L) {
    return(invisible())
  }
  given <- names(dots)
  if (is.null(given)) {
    given <- rep("", length(dots))
  }
  removed <- removed_arguments[[fn]]
  hit <- intersect(given, names(removed))
  if (length(hit)) {
    qt_abort(
      "querytest_invalid_argument_error",
      unname(removed[[hit[[1L]]]]),
      call = call,
      argument = hit[[1L]]
    )
  }
  valid <- names(formals(get(fn, mode = "function")))
  valid <- valid[seq_along(valid) > match("...", valid)]
  named <- given[given != ""]
  unnamed <- vapply(dots[given == ""], function(x) {
    text <- paste(deparse(x, width.cutoff = 60L, nlines = 1L), collapse = " ")
    if (nchar(text) > 40L) paste0(substr(text, 1L, 37L), "...") else text
  }, "")
  near <- unique(unlist(lapply(named, suggest, candidates = valid, n = 1L, max_dist = 2L)))
  msg <- paste0(
    "Arguments of `", fn, "()` after `", after, "` must be named: ",
    paste0("`", valid, "`", collapse = ", "), ".",
    if (length(named)) {
      paste0(
        " `", fn, "()` has no argument ", paste0("`", named, "`", collapse = ", "), ".",
        if (length(near)) paste0(" Did you mean ", paste0("`", near, "`", collapse = " or "), "?")
      )
    },
    if (length(unnamed)) {
      paste0(" Unnamed: ", paste0("`", unnamed, "`", collapse = ", "), ".")
    },
    if ("target_dialect" %in% names(removed) && length(unnamed) &&
        is.character(dots[given == ""][[1L]])) {
      paste0("\n", removed[["target_dialect"]])
    }
  )
  qt_abort(
    "querytest_invalid_argument_error",
    msg,
    call = call,
    argument = if (length(named)) named[[1L]] else "..."
  )
}
