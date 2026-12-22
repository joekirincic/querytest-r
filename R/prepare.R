# The input pipeline every entry point runs before calling querytest-py:
# validate the R inputs, ask the bridge how the tables and keys match and
# which columns each mock's `types` type, apply the policy checks that need
# that analysis, then marshal the mocks and their types.
#
# `strict` is the caller's `strict` argument (FALSE where there is none).
# `render` is TRUE for the paths that build mock CTEs (render_mocked(),
# run_mocked(), to_sql()); analyze() and translation_gaps() never fail on
# mock rows, as in querytest-py, nor warn about their values.
prepare_inputs <- function(sql, mocks, source_dialect, call,
                           strict = FALSE, render = FALSE) {
  sql <- check_sql(sql, call)
  check_string(source_dialect, "source_dialect", call)
  validate_mocks(mocks, call)
  check_dialects(source_dialect, call = call)

  matching <- match_tables(sql, mocks, source_dialect, call)
  if (isTRUE(strict)) {
    check_unused_mocks(matching, call)
  }

  split <- split_mocks(mocks)
  check_zero_row_columns(split$rows, source_dialect, call)
  matched <- match_mock_types(split, source_dialect, call)
  encoded <- encode_inputs(split$rows, split$types, matched, call)
  if (render) {
    check_mock_columns(encoded, split$rows, matching, call)
    check_missing_schemas(encoded$needs_schema, matching, matched, call)
  }
  if (length(encoded$types)) {
    encoded$types <- resolve_mock_types(
      encoded$types,
      resolve_type_names(encoded$types, source_dialect, call),
      sqlglot_type_names(call),
      source_dialect,
      links = lapply(matched, `[[`, "applied"),
      from_types = encoded$from_types,
      call = call
    )
  }
  if (render) {
    # Only mocks the query uses: an unused mock never reaches the SQL.
    tzless <- tzless_datetime_columns(split$rows)
    used <- matching$mock_keys[tzless$table] %in% matching$mocked
    tzless <- tzless[used, , drop = FALSE]
    if (nrow(tzless)) {
      signal_tzless_datetimes(paste0(tzless$table, ".", tzless$column), call)
    }
  }
  list(
    sql = sql,
    mocks = encoded$mocks,
    types = types_payload(encoded$types),
    matching = matching,
    ignored_types = ignored_types(matched, matching)
  )
}
