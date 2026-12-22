# Argument validation that R can do better than Python: dialect names
# (querytest-r#34) and `connection`. Dialect names are checked against the installed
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

# The name is checked here; settings, if any, by the dialect's parser, whose
# message is passed on (as querytest-py does).
check_dialect <- function(x, arg, valid, call = NULL) {
  name <- dialect_name(x)
  if (name %in% valid) {
    problem <- if (grepl(",", x, fixed = TRUE)) dialect_settings_error(x, call)
    if (!is.null(problem)) {
      qt_abort(
        "querytest_invalid_argument_error",
        paste0(
          "`", arg, "` is \"", x, "\": ", problem,
          " The settings a dialect name takes are listed in `?querytest::dialects`."
        ),
        call = call,
        argument = arg,
        dialect = x
      )
    }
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
      "`", arg, "` is \"", x, "\", which is not a dialect name querytest knows.",
      if (length(near)) {
        paste0(" Did you mean ", paste0("\"", near, "\"", collapse = " or "), "?")
      },
      " The accepted names are listed in `?querytest::dialects`."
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

check_params <- function(params, call = NULL) {
  if (is.null(params) || is.list(params) || (is.atomic(params) && is.null(dim(params)))) {
    return(invisible(params))
  }
  qt_abort(
    "querytest_invalid_argument_error",
    paste0(
      "`params` must be NULL, a list or an atomic vector of values to bind, ",
      "not ", describe_obj(params), "."
    ),
    call = call,
    argument = "params"
  )
}

check_connection <- function(connection, call = NULL) {
  if (is.null(connection)) {
    return(invisible(connection))
  }
  if (!inherits(connection, "DBIConnection")) {
    qt_abort(
      "querytest_invalid_argument_error",
      paste0(
        "`connection` must be a DBI connection (a `DBIConnection`, e.g. from ",
        "`DBI::dbConnect()`) or NULL, not ", describe_obj(connection), "."
      ),
      call = call,
      argument = "connection"
    )
  }
  if (!DBI::dbIsValid(connection)) {
    qt_abort(
      "querytest_invalid_argument_error",
      "`connection` is no longer valid: it has been disconnected.",
      call = call,
      argument = "connection"
    )
  }
  invisible(connection)
}

# Arguments after `source_dialect` (after `select_cte` in to_sql()) are
# named-only, as they are keyword-only in Python querytest: the functions put
# `...` there and call this, so an old positional call fails here instead of
# shifting into the wrong argument. The dots are read with substitute(),
# never evaluated.
#
# An argument that was removed or renamed is not ignored, nor taken for a
# typo: it fails with a message naming what replaced it. The package is not
# on CRAN, so there is no deprecation period (docs/adr/0002).
#
# `schemas` went from every function that took it (querytest-r#107): a
# table's column types now go with its mock, through mock_table(). Even
# `schemas = NULL` is an error, as `schemas=None` is in Python querytest.
#
# `{fn}` in a message stands for the function the user called, filled in by
# removed_message(): expect_query_result() passes its `...` to run_mocked(),
# and its errors name expect_query_result() (querytest-r#107).
schemas_removed <- paste0(
  "`{fn}()` no longer takes `schemas`: a table's column types now go ",
  "with its mock, as `mock_table(df, types = ...)`. Write ",
  "`mocks = list(orders = mock_table(df, types = list(amount = ",
  "\"DECIMAL(12, 2)\")))` where you wrote `mocks = list(orders = df), ",
  "schemas = list(orders = c(amount = \"DECIMAL(12, 2)\"))`. A list of types ",
  "for many tables is looked up per mock: ",
  "`mock_table(df, types = registry[[\"orders\"]])`."
)

removed_arguments <- list(
  analyze = c(
    schemas = schemas_removed
  ),
  render_mocked = c(
    schemas = schemas_removed,
    target_dialect = paste0(
      "`{fn}()` no longer takes `target_dialect`: it renders the ",
      "query in `source_dialect`. For the rewritten query in another ",
      "dialect, use `to_sql(analyze(sql, mocks, source_dialect), \"duckdb\")`."
    ),
    strict_translation = paste0(
      "`{fn}()` no longer takes `strict_translation`: it renders the ",
      "query in `source_dialect`, which has no translation gaps. ",
      "`run_mocked()` still takes it."
    )
  ),
  run_mocked = c(
    schemas = schemas_removed,
    target_dialect = paste0(
      "`{fn}()` no longer takes `target_dialect`: it renders the query ",
      "for the database it runs on, DuckDB with no `connection`, SQLite for a ",
      "SQLite `connection`, and `source_dialect` for any other. See ",
      "`?run_mocked`."
    ),
    con = paste0(
      "`con` is now called `connection`, as in Python querytest: write ",
      "`connection = con`."
    )
  )
)

# Options that were renamed, and what replaced them. A set option under its
# old name is an error, not silently ignored: otherwise a project's default
# connection would quietly stop being used.
removed_options <- c(
  querytest.con = paste0(
    "The `querytest.con` option is now `querytest.connection`, after ",
    "`run_mocked()`'s `connection` argument. Set ",
    "`options(querytest.connection = <your factory>, querytest.con = NULL)`."
  )
)

check_removed_options <- function(call = NULL) {
  set <- names(removed_options)[
    !vapply(names(removed_options), function(o) is.null(getOption(o)), logical(1))
  ]
  if (length(set)) {
    qt_abort(
      "querytest_invalid_argument_error",
      unname(removed_options[[set[[1L]]]]),
      call = call,
      argument = set[[1L]]
    )
  }
  invisible()
}

# The message for `arg`, removed from `fn`, naming `called`: the function
# the user called, which passed it on to `fn`.
removed_message <- function(fn, arg, called = fn) {
  gsub("{fn}", called, unname(removed_arguments[[fn]][[arg]]), fixed = TRUE)
}

# The error for a removed argument of `fn`, if any of `given` is one. The
# message names `called`.
check_removed_arguments <- function(given, fn, call = NULL, called = fn) {
  hit <- intersect(given, names(removed_arguments[[fn]]))
  if (length(hit)) {
    qt_abort(
      "querytest_invalid_argument_error",
      removed_message(fn, hit[[1L]], called),
      call = call,
      argument = hit[[1L]]
    )
  }
  invisible()
}

# Names given to expect_query_result() that neither it nor run_mocked(), which
# gets its `...`, has, so that the error is about the function the user
# called and suggests its own arguments too.
check_passed_on <- function(given, call = NULL) {
  after_dots <- function(fn) {
    args <- names(formals(fn))
    args[seq_along(args) > match("...", args)]
  }
  valid <- union(after_dots(run_mocked), after_dots(expect_query_result))
  unknown <- setdiff(given, valid)
  if (length(unknown) == 0L) {
    return(invisible())
  }
  near <- unique(unlist(lapply(unknown, suggest, candidates = valid, n = 1L, max_dist = 2L)))
  qt_abort(
    "querytest_invalid_argument_error",
    paste0(
      "`expect_query_result()` has no argument ", quoted(unknown), ".",
      if (length(near)) paste0(" Did you mean ", quoted_or(near), "?"),
      " By name, it takes ", quoted(valid), "."
    ),
    call = call,
    argument = unknown[[1L]]
  )
}

check_named_only <- function(..., fn, after, call = NULL) {
  dots <- as.list(substitute(list(...)))[-1L]
  if (length(dots) == 0L) {
    return(invisible())
  }
  given <- names(dots)
  if (is.null(given)) {
    given <- rep("", length(dots))
  }
  check_removed_arguments(given, fn, call)
  removed <- removed_arguments[[fn]]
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
      paste0("\n", removed_message(fn, "target_dialect"))
    }
  )
  qt_abort(
    "querytest_invalid_argument_error",
    msg,
    call = call,
    argument = if (length(named)) named[[1L]] else "..."
  )
}

# analyze() takes nothing after `source_dialect`; its `...` is there only so
# that the removed `schemas`, which was its fourth argument, fails with a
# message saying what to write, by name or by position, as in Python
# querytest. The dots are read with substitute(), never evaluated.
check_no_more <- function(..., fn, call = NULL) {
  dots <- as.list(substitute(list(...)))[-1L]
  if (length(dots) == 0L) {
    return(invisible())
  }
  given <- names(dots)
  if (is.null(given)) {
    given <- rep("", length(dots))
  }
  check_removed_arguments(given, fn, call)
  if (given[[1L]] == "") {
    qt_abort(
      "querytest_invalid_argument_error",
      removed_message(fn, "schemas"),
      call = call,
      argument = "schemas"
    )
  }
  qt_abort(
    "querytest_invalid_argument_error",
    paste0(
      "`", fn, "()` has no argument ", paste0("`", given[given != ""], "`", collapse = ", "),
      "."
    ),
    call = call,
    argument = given[given != ""][[1L]]
  )
}
