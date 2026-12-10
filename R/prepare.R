# The input pipeline every entry point runs before calling querytest-py:
# validate the R inputs, ask the bridge how the tables and keys match, apply
# the policy checks that need that analysis, then marshal mocks and schemas.
#
# `strict` is the caller's `strict` argument (FALSE where there is none).
# `render` is TRUE for the paths that build mock CTEs (render_mocked(),
# run_mocked(), to_sql()); analyze() and translation_gaps() never fail on
# mock rows, as in querytest-py, nor warn about their values.
prepare_inputs <- function(sql, mocks, source_dialect, schemas, call,
                           strict = FALSE, render = FALSE) {
  sql <- check_sql(sql, call)
  check_string(source_dialect, "source_dialect", call)
  validate_mocks(mocks, call)
  schemas <- normalize_schemas(schemas, call)
  check_dialects(source_dialect, call = call)

  matching <- match_tables(sql, mocks, schemas, source_dialect, call)
  if (isTRUE(strict)) {
    check_unused_mocks(matching, call)
    check_unused_schemas(matching, call)
  }

  encoded <- encode_inputs(
    mocks, schemas, matching$mock_keys, matching$schema_keys, call
  )
  if (render) {
    check_mock_columns(encoded, mocks, matching, call)
    check_missing_schemas(encoded$needs_schema, matching, schemas, call)
  }
  if (!is.null(encoded$schemas)) {
    encoded$schemas <- resolve_schema_types(
      encoded$schemas,
      resolve_type_names(encoded$schemas, source_dialect, call),
      sqlglot_type_names(call),
      source_dialect,
      call
    )
  }
  if (render) {
    # Only mocks the query uses: an unused mock never reaches the SQL.
    tzless <- tzless_datetime_columns(mocks)
    used <- matching$mock_keys[tzless$table] %in% matching$mocked
    tzless <- tzless[used, , drop = FALSE]
    if (nrow(tzless)) {
      signal_tzless_datetimes(paste0(tzless$table, ".", tzless$column), call)
    }
  }
  list(
    sql = sql,
    mocks = encoded$mocks,
    schemas = schemas_payload(encoded$schemas),
    matching = matching
  )
}
