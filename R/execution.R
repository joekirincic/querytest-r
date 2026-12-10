# Errors raised while executing the rewritten SQL (querytest-r#33). The
# database's own error is wrapped as a `querytest_execution_error` carrying
# the SQL that failed and the original condition, with the internal mock CTE
# names translated back to table names and, where querytest can tell, a hint.

run_query <- function(con, rendered, mocks, source_dialect, target_dialect,
                      call = NULL) {
  tryCatch(
    DBI::dbGetQuery(con, rendered$sql),
    error = function(e) {
      abort_execution(
        e, rendered$sql,
        execution_info(rendered$matching, mocks, source_dialect, target_dialect),
        call
      )
    }
  )
}

execution_info <- function(m, mocks, source_dialect, target_dialect) {
  used <- m$mock_keys[m$mock_keys %in% m$mocked]
  used <- used[!duplicated(used)]
  list(
    mock_columns = stats::setNames(
      lapply(names(used), function(key) names(mocks[[key]])),
      unname(used)
    ),
    passthrough = m$passthrough,
    source_dialect = source_dialect,
    target_dialect = if (is.null(target_dialect)) source_dialect else target_dialect
  )
}

abort_execution <- function(parent, sql, info, call = NULL) {
  msg <- translate_mock_names(conditionMessage(parent), names(info$mock_columns))
  hint <- execution_hints(msg, info)
  qt_abort(
    "querytest_execution_error",
    paste0(
      "The database could not run the rewritten query:\n", msg,
      lines_after(paste0("Hint: ", hint)[length(hint) > 0L]),
      "\nThe rewritten SQL is in the error's `sql` field."
    ),
    call = call,
    sql = sql,
    parent = parent,
    hint = hint
  )
}

# querytest-py names each mock CTE "__qt_mock__" plus its normalized name,
# with dots as "__" and any other character outside [A-Za-z0-9_] as "_", and
# a "_2", "_3", ... suffix when that name would clash. Each such name in the
# message is mapped back to the one mocked table it can belong to; a name
# that matches no mocked table, or more than one, is decoded by the rule.
translate_mock_names <- function(msg, mocked) {
  tokens <- unique(regmatches(msg, gregexpr("__qt_mock__[A-Za-z0-9_]+", msg))[[1L]])
  bases <- mock_cte_base(mocked)
  for (token in tokens[order(nchar(tokens), decreasing = TRUE)]) {
    name <- mocked[bases == token]
    if (length(name) != 1L) {
      name <- mocked[bases == sub("_[0-9]+$", "", token)]
    }
    if (length(name) != 1L) {
      name <- gsub("__", ".", sub("^__qt_mock__", "", token), fixed = TRUE)
    }
    msg <- gsub(paste0(token, "(?![A-Za-z0-9_])"), name, msg, perl = TRUE)
  }
  msg
}

mock_cte_base <- function(names) {
  body <- gsub(".", "__", names, fixed = TRUE)
  paste0("__qt_mock__", gsub("[^A-Za-z0-9_]", "_", body))[seq_along(names)]
}

# Each hint: the error-message patterns it answers (DuckDB's and Postgres's
# wording), and a function of the captured name that returns the hint, or
# NULL when querytest cannot be sure. A wrong hint is worse than none, so
# each one fires only when the facts back it.
execution_hint_table <- list(
  missing_column = list(
    patterns = c(
      'Referenced column "([^"]+)" not found',
      'does not have a column named "([^"]+)"',
      'column "([^"]+)" does not exist',
      "column [A-Za-z0-9_]+\\.([A-Za-z0-9_]+) does not exist"
    ),
    hint = function(col, info) {
      cols <- info$mock_columns
      if (length(cols) == 0L ||
          any(vapply(cols, function(x) tolower(col) %in% tolower(x), logical(1)))) {
        return(NULL)
      }
      paste0(
        "No mock has a column `", col, "`. If the query reads it from a ",
        "mocked table, add it to that mock. Mocked: ",
        paste0(
          "`", names(cols), "` (",
          vapply(cols, function(x) paste0("`", x, "`", collapse = ", "), character(1)),
          ")",
          collapse = "; "
        ),
        "."
      )
    }
  ),
  unknown_function = list(
    patterns = c(
      "Function with name \"?([A-Za-z0-9_.]+)\"? does not exist",
      "function ([A-Za-z0-9_.]+)\\(.*\\) does not exist"
    ),
    hint = function(fn, info) {
      paste0(
        "`", fn, "` is not a function in the database that ran the query, ",
        "which received it as \"", info$target_dialect, "\" SQL. Is `sql` ",
        "really written in \"", info$source_dialect, "\"? If not, set ",
        "`source_dialect` to the dialect it is written in."
      )
    }
  ),
  missing_table = list(
    patterns = c(
      "Table with name \"?([A-Za-z0-9_.]+)\"? does not exist",
      'relation "([^"]+)" does not exist'
    ),
    hint = function(table, info) {
      p <- tolower(info$passthrough)
      t <- tolower(table)
      if (!(t %in% p || t %in% sub("^.*\\.", "", p))) {
        return(NULL)
      }
      paste0(
        "`", table, "` is a passthrough table (no mock matched it), so it ",
        "was read from `connection`, which has no such table. Mock it, or check ",
        "its name."
      )
    }
  ),
  conversion = list(
    patterns = c("Conversion Error", "invalid input syntax for type"),
    hint = function(match, info) {
      paste0(
        "A value could not be converted to another type. If it is a mock ",
        "value, check that it can be cast to its column's type (from ",
        "`schemas`, or inferred from its R class: see `?render_mocked`)."
      )
    }
  )
)

execution_hints <- function(msg, info) {
  hints <- character()
  for (entry in execution_hint_table) {
    for (pattern in entry$patterns) {
      m <- regmatches(msg, regexec(pattern, msg))[[1L]]
      if (length(m)) {
        h <- entry$hint(if (length(m) > 1L) m[[2L]] else m[[1L]], info)
        if (!is.null(h)) {
          hints <- c(hints, h)
        }
        break
      }
    }
  }
  hints
}
