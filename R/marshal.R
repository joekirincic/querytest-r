# Mock marshalling (decided in querytest-r#6) and schema normalization
# (querytest-r#7). Everything here is pure R: it turns the user's `mocks` and
# `schemas` into plain lists that reticulate converts predictably, and raises
# classed conditions for anything that would otherwise collapse or mistype
# silently on the way across. No Python is touched, so all of it is testable
# without a Python environment.
#
# Payload shape, per mock:
#   list(list(name = "id", kind = "plain", values = list(1L, NULL, 3L)), ...)
# `kind` is "plain" (sent as-is), "date" or "datetime" (sent as ISO strings),
# or "int64" (sent as decimal strings); the non-plain kinds are decoded by
# inst/python/querytest_bridge.py. NA is sent as NULL -> None.

# `mock_keys` and `schema_keys` are the normalized keys from the pre-render
# analysis (named by the keys as written), so a schema keyed `Orders` applies
# to a mock keyed `orders` exactly when querytest-py would apply it. Without
# them, keys are compared as written.
#
# Type inference (querytest-r#23): a column with no schema entry gets one
# from its R class when its values cannot type it (see infer_type()). The
# inferred entries are merged into the user's matching schema entry, or into
# a new entry keyed like the mock, so querytest-py sees one schema per table.
# The user's own entries always win.
encode_inputs <- function(mocks, schemas, mock_keys = NULL, schema_keys = NULL,
                          call = NULL) {
  if (is.null(mock_keys)) {
    mock_keys <- stats::setNames(names(mocks), names(mocks))
  }
  if (is.null(schema_keys)) {
    schema_keys <- stats::setNames(names(schemas), names(schemas))
  }
  if (is.null(schemas)) {
    schemas <- list()
  }

  payload <- vector("list", length(mocks))
  names(payload) <- names(mocks)
  needs_schema <- list()
  schema_extra <- list()
  no_columns <- character()
  for (table in names(mocks)) {
    df <- mocks[[table]]
    keys <- names(schema_keys)[schema_keys == mock_keys[[table]]]
    declared <- unique(unlist(lapply(schemas[keys], names), use.names = FALSE))
    payload[[table]] <- encode_mock(df, table, call)
    if (ncol(df) == 0L) {
      no_columns <- c(no_columns, table)
    }
    if (nrow(df) == 0L) {
      for (key in keys) {
        check_zero_row_shape(df, schemas[[key]], table, call)
      }
    } else {
      # A schema column the mock lacks: usually a typo in `schemas`.
      extra <- setdiff(declared, names(df))
      if (length(extra)) {
        schema_extra[[table]] <- data.frame(table = table, column = extra)
      }
    }

    undeclared <- setdiff(names(df), declared)
    inferred <- vapply(df[undeclared], infer_type, character(1))
    inferred <- inferred[!is.na(inferred)]
    bare_na <- undeclared[vapply(df[undeclared], is_bare_na, logical(1))]
    if (length(bare_na)) {
      needs_schema[[table]] <- data.frame(table = table, column = bare_na)
    }

    if (length(inferred)) {
      if (length(keys) == 0L) {
        keys <- table
        schemas[[table]] <- inferred
      } else {
        for (key in keys) {
          schemas[[key]] <- c(schemas[[key]], inferred)
        }
      }
    }
    # Python takes a zero-row mock's columns from its schema, so its order
    # must follow the data frame.
    if (nrow(df) == 0L) {
      for (key in keys) {
        s <- schemas[[key]]
        schemas[[key]] <- s[intersect(names(df), names(s))]
      }
    }
  }

  # `schemas` is returned normalized (uppercase types, inferred entries added,
  # zero-row mocks reordered) but not yet converted: type names are validated
  # against Python first. `needs_schema` lists the columns whose type nothing
  # can supply: entirely-NA logical columns with no schema entry.
  # `schema_extra` lists the schema columns a mock with rows does not have,
  # and `no_columns` the mocks with no columns at all; both are errors for a
  # mock the query uses (check_mock_columns()).
  empty <- data.frame(table = character(), column = character())
  list(
    mocks = payload,
    schemas = if (length(schemas)) schemas else NULL,
    needs_schema = do.call(rbind, c(list(empty), unname(needs_schema))),
    schema_extra = do.call(rbind, c(list(empty), unname(schema_extra))),
    no_columns = no_columns
  )
}

# The SQL type R supplies for a column with no schema entry, or NA when its
# values type it. One rule: a column's type comes from its values; where there
# are no values to read it from (zero rows, or entirely NA) or a value has
# no literal form (dates, date-times, integer64, NaN and +-Inf), it comes
# from the R class. A bare `NA`
# column is the exception: its class (logical) is usually not what was meant.
infer_type <- function(x) {
  if (inherits(x, "integer64")) {
    return("BIGINT")
  }
  if (inherits(x, "Date")) {
    return("DATE")
  }
  if (inherits(x, c("POSIXct", "POSIXlt"))) {
    return("TIMESTAMP")
  }
  # A double is a DOUBLE, as a Python float is in querytest-py: a bare
  # decimal literal such as 0.1 is a DECIMAL in DuckDB (and a NUMERIC in
  # Postgres), so arithmetic on it was decimal arithmetic. NaN and +-Inf have
  # no literal form at all (querytest-r#30).
  if (is.double(x) && !is.object(x) && is.null(dim(x))) {
    return("DOUBLE")
  }
  if (length(x) > 0L && (!all(value_missing(x)) || is_bare_na(x))) {
    return(NA_character_)
  }
  class_type(x)
}

class_type <- function(x) {
  if (is.factor(x)) {
    return("VARCHAR")
  }
  if (is.object(x) || !is.null(dim(x))) {
    return(NA_character_)
  }
  switch(
    typeof(x),
    logical = "BOOLEAN",
    integer = "INT",
    double = "DOUBLE",
    character = "VARCHAR",
    NA_character_
  )
}

# NA of every type, but not NaN: NaN is a value.
value_missing <- function(x) {
  if (is.double(x)) is.na(x) & !is.nan(x) else is.na(x)
}

is_bare_na <- function(x) {
  length(x) > 0L && is.logical(x) && !is.object(x) && all(is.na(x))
}

validate_mocks <- function(mocks, call = NULL) {
  if (!is.list(mocks) || is.data.frame(mocks)) {
    qt_abort(
      "querytest_invalid_mocks_error",
      paste0(
        "`mocks` must be a named list of data frames, not ",
        describe_obj(mocks), ".",
        if (is.data.frame(mocks)) " Wrap it: `list(<table name> = df)`."
      ),
      call = call
    )
  }
  keys <- names(mocks)
  if (length(mocks) > 0L && (is.null(keys) || anyNA(keys) || any(keys == ""))) {
    bad <- if (is.null(keys)) seq_along(mocks) else which(is.na(keys) | keys == "")
    qt_abort(
      "querytest_invalid_mocks_error",
      paste0(
        "Every element of `mocks` must be named with its table name; ",
        "unnamed element(s) at position ", paste(bad, collapse = ", "), "."
      ),
      call = call
    )
  }
  dups <- unique(keys[duplicated(keys)])
  if (length(dups) > 0L) {
    qt_abort(
      "querytest_invalid_mocks_error",
      paste0("`mocks` has duplicated table name(s): ", quoted(dups), "."),
      call = call
    )
  }
  for (table in keys) {
    df <- mocks[[table]]
    if (!is.data.frame(df)) {
      qt_abort(
        "querytest_invalid_mocks_error",
        paste0(
          "Mock ", quoted(table), " must be a data frame, not ",
          describe_obj(df), "."
        ),
        call = call
      )
    }
    cols <- names(df)
    if (anyNA(cols) || any(cols == "") || anyDuplicated(cols)) {
      qt_abort(
        "querytest_mock_shape_error",
        paste0(
          "Mock ", quoted(table),
          " must have non-empty, unique column names; it has ",
          quoted(cols), "."
        ),
        call = call
      )
    }
  }
  invisible(mocks)
}

encode_mock <- function(df, table, call = NULL) {
  cols <- lapply(names(df), function(col) {
    encode_column(df[[col]], col, table, call)
  })
  unname(cols)
}

encode_column <- function(x, col, table, call = NULL) {
  if (inherits(x, "POSIXlt")) {
    x <- as.POSIXct(x)
  }

  if (inherits(x, "integer64") && is.null(dim(x))) {
    return(encode_integer64(x, col, table, call))
  }

  if (is.factor(x)) {
    kind <- "plain"
    values <- as.character(x)
  } else if (inherits(x, "Date") && is.null(dim(x))) {
    kind <- "date"
    values <- format(x, "%Y-%m-%d")
  } else if (inherits(x, "POSIXct") && is.null(dim(x))) {
    kind <- "datetime"
    values <- format_posixct(x)
  } else if (!is.object(x) && is.null(dim(x)) &&
             typeof(x) %in% c("logical", "integer", "double", "character")) {
    kind <- "plain"
    values <- x
  } else {
    qt_abort(
      "querytest_unsupported_column_error",
      paste0(
        "Mock ", quoted(table), " column ", quoted(col), " has class ",
        quoted(class(x)), ", which querytest cannot send to SQL. ",
        "Supported: logical, integer, double, character, factor, Date, ",
        "POSIXct and POSIXlt. Convert it first (e.g. `as.numeric()` or ",
        "`as.character()`) and add a schema entry if the type matters."
      ),
      call = call,
      column = col,
      column_class = class(x)
    )
  }

  # NA of every type becomes NULL -> None. NaN is not NA here: it is a value.
  missing <- value_missing(x)
  values <- as.list(unname(values))
  values[missing] <- list(NULL)

  list(name = col, kind = kind, values = values)
}

# integer64 (bit64) is sent as exact decimal strings, which the bridge turns
# into Python ints (querytest-r#26); its type is inferred as BIGINT. Its S3
# methods for as.character() and is.na() live in bit64, which must be
# installed for such a column to exist at all.
encode_integer64 <- function(x, col, table, call = NULL) {
  if (!has_bit64()) {
    qt_abort(
      "querytest_unsupported_column_error",
      paste0(
        "Mock ", quoted(table), " column ", quoted(col), " is an integer64 ",
        "column, which needs the bit64 package: `install.packages(\"bit64\")`."
      ),
      call = call,
      column = col,
      column_class = class(x)
    )
  }
  values <- as.list(unname(as.character(x)))
  values[is.na(x)] <- list(NULL)
  list(name = col, kind = "int64", values = values)
}

has_bit64 <- function() requireNamespace("bit64", quietly = TRUE)

# A POSIXct is an instant, and SQL sees it on the UTC clock (querytest-r#24):
# the same text on every machine, correct for TIMESTAMPTZ, and a TIMESTAMP
# mock holds the UTC wall clock, which DuckDB's R driver returns as the same
# instant. Microseconds is Python datetime's precision limit.
#
# The fraction is rounded to the nearest microsecond, where `%OS6` truncates
# (querytest-r#39): the double nearest to 21.674775 lies just below it, so
# truncation sent .674774 for about half of all values. Splitting off the
# whole seconds first keeps the subtraction exact; a fraction that rounds up
# to a full second carries.
format_posixct <- function(x) {
  if (length(x) == 0L) {
    return(character())
  }
  secs <- as.numeric(x)
  whole <- floor(secs)
  micros <- round((secs - whole) * 1e6)
  carry <- !is.na(micros) & micros >= 1e6
  whole[carry] <- whole[carry] + 1
  micros[carry] <- 0
  out <- paste0(
    format(.POSIXct(whole, tz = "UTC"), "%Y-%m-%dT%H:%M:%S"),
    sprintf(".%06.0f", micros),
    "+00:00"
  )
  out[!is.finite(secs)] <- NA_character_
  out
}

# Mock date-time columns with no time zone (querytest-r#45), as a data frame
# of `table` and `column`. A POSIXct with an empty or missing `tzone` was
# usually made from text in the machine's time zone
# (`as.POSIXct("2024-01-31 21:00:00")`), so the same fixture is a different
# instant on a machine in another zone. Only a column with a value counts: an
# empty or all-NA column is the same everywhere. A POSIXlt made without `tz`
# records the zone's name when the TZ environment variable is set, and then
# cannot be told apart from one given that zone.
tzless_datetime_columns <- function(mocks) {
  found <- lapply(names(mocks), function(table) {
    df <- mocks[[table]]
    cols <- names(df)[vapply(df, has_no_time_zone, logical(1))]
    data.frame(table = rep(table, length(cols)), column = cols)
  })
  do.call(
    rbind,
    c(list(data.frame(table = character(), column = character())), found)
  )
}

has_no_time_zone <- function(x) {
  if (!inherits(x, "POSIXt") || !is.null(dim(x)) || all(is.na(x))) {
    return(FALSE)
  }
  tz <- attr(x, "tzone")
  length(tz) == 0L || is.na(tz[[1L]]) || !nzchar(tz[[1L]])
}

# For a zero-row mock, Python takes the columns from the schema alone, so the
# data frame's own column names never reach it. A schema column the data
# frame lacks would silently add a column, so it is an error. Columns the
# schema leaves out are inferred from their class.
check_zero_row_shape <- function(df, table_schema, table, call = NULL) {
  extra <- setdiff(names(table_schema), names(df))
  if (length(extra) > 0L) {
    qt_abort(
      "querytest_mock_shape_error",
      paste0(
        "Mock ", quoted(table), " has zero rows, and its schema names ",
        "column(s) the data frame does not have: ", quoted(extra), "."
      ),
      call = call
    )
  }
  invisible(table_schema)
}

# `schemas` is a named list keyed by table name; each element is a named
# character vector (or named list of strings) mapping column -> sqlglot type
# name, kept as written (the parser is case-insensitive). Returns NULL or a
# named list of named character vectors.
normalize_schemas <- function(schemas, call = NULL) {
  if (is.null(schemas)) {
    return(NULL)
  }
  bad_container <- function(msg) {
    qt_abort("querytest_invalid_schemas_error", msg, call = call)
  }
  if (!is.list(schemas) || is.data.frame(schemas)) {
    bad_container(paste0(
      "`schemas` must be a named list of named character vectors, e.g. ",
      "`list(orders = c(id = \"INT\", placed = \"DATE\"))`, not ",
      describe_obj(schemas), "."
    ))
  }
  if (length(schemas) == 0L) {
    return(NULL)
  }
  keys <- names(schemas)
  if (is.null(keys) || anyNA(keys) || any(keys == "") || anyDuplicated(keys)) {
    bad_container("Every element of `schemas` must have a unique table name.")
  }
  out <- lapply(keys, function(table) {
    s <- schemas[[table]]
    if (inherits(s, "querytest_type")) {
      bad_container(paste0(
        "Schema ", quoted(table), " must name its columns: put the ",
        "`querytest_type()` in a named list, e.g. ",
        "`list(placed = querytest_type(\"DATE\"))`."
      ))
    }
    if (is.list(s) && all(vapply(s, function(v) is.character(v) && length(v) == 1L, logical(1)))) {
      # A querytest_type() travels as a marker string (R/types.R).
      s <- vapply(s, function(v) {
        if (inherits(v, "querytest_type")) as_type_marker(v) else v
      }, character(1))
    }
    cols <- names(s)
    if (!is.character(s) || length(s) == 0L || is.null(cols) || anyNA(s) ||
        anyNA(cols) || any(cols == "") || anyDuplicated(cols)) {
      bad_container(paste0(
        "Schema ", quoted(table), " must be a named character vector of ",
        "type names with unique column names, e.g. ",
        "`c(id = \"INT\", placed = \"DATE\")`, or a named list of type ",
        "names and `querytest_type()`s."
      ))
    }
    stats::setNames(unname(s), cols)
  })
  names(out) <- keys
  out
}

# Check every type string, as written, against sqlglot's type parser in the
# source dialect (querytest-r#27). `resolved` maps each string to TRUE when
# the parser accepts it, so parameterized and nested types (DECIMAL(18, 2),
# INT[], STRUCT<a INT>) pass and are sent unchanged, as are aliases such as
# INTEGER. An unknown name gets a near-miss suggestion from `valid` (sqlglot's
# type names), and the classes Python's SchemaTypeError maps to.
resolve_schema_types <- function(schemas, resolved, valid, dialect = "source", call = NULL) {
  for (table in names(schemas)) {
    types <- schemas[[table]]
    marker <- is_type_marker(types)
    ok <- ifelse(
      marker,
      type_marker_name(types) %in% valid,
      unname(resolved[types])
    )
    bad <- is.na(ok) | !ok
    if (any(bad)) {
      i <- which(bad)[[1L]]
      col <- names(types)[[i]]
      type <- types[[i]]
      base <- if (marker[[i]]) {
        type_marker_name(type)
      } else {
        trimws(sub("[(<\\[].*$", "", type))
      }
      near <- if (nzchar(base)) suggest(toupper(base), valid) else character()
      qt_abort(
        c("querytest_schema_type_error", "querytest_invalid_schemas_error"),
        paste0(
          "`schemas` key ", quoted(table), " column ", quoted(col), ": ",
          describe_type(type), " is not a SQL type. ",
          if (marker[[i]]) {
            "Give `querytest_type()` the name of one"
          } else {
            paste0(
              "Give a `querytest_type()` or a type string in the ", dialect,
              " dialect, such as \"DECIMAL(18, 2)\""
            )
          },
          ".",
          if (length(near)) {
            paste0(" Did you mean ", quoted(near), "?")
          }
        ),
        call = call,
        table = table,
        column = col
      )
    }
  }
  schemas
}

suggest <- function(x, candidates, n = 3L, max_dist = 3L) {
  d <- utils::adist(x, candidates, ignore.case = TRUE)[1L, ]
  keep <- d <= max(max_dist, nchar(x) %/% 3L)
  utils::head(candidates[keep][order(d[keep])], n)
}

schemas_payload <- function(schemas) {
  if (is.null(schemas)) {
    return(NULL)
  }
  # A querytest_type() goes to the bridge as list(querytest_type = name),
  # which it turns into the enum member.
  lapply(schemas, function(s) {
    lapply(s, function(type) {
      if (is_type_marker(type)) list(querytest_type = type_marker_name(type)) else type
    })
  })
}

quoted <- function(x) paste0("`", x, "`", collapse = ", ")

describe_obj <- function(x) {
  if (is.null(x)) "NULL" else paste0("an object of class ", quoted(class(x)))
}
