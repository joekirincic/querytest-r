# 5. Column types travel with their mock

Date: 2026-12-21

Status: accepted

## Context

Column types were a second argument, `schemas`, keyed by the same table
names as `mocks`. The two lists could fall out of step, and the package
carried checks whose only job was to police that:
`querytest_unused_schema_error`, `plan$unused_schemas`, the
`querytest_mock_shape_error` for a type whose column the mock lacked, and
suggestions for schema keys. A team that keeps one list of column types for
its warehouse could not use it: passed whole, it raised
`querytest_unused_schema_error` for the tables a test did not mock, and with
`strict = FALSE`, `querytest_mock_shape_error` for every column the mock
left out.

Python querytest 0.4.0 replaced `schemas` with types attached to each mock,
`mock_table(rows, types=...)` (querytest-py#109, its ADR 0010). The public
APIs are meant to be identical (ADR 0002), and the R bridge passed
`schemas=` to Python, which 0.4.0 refuses. querytest-r#107 makes the same
change here.

## Decision

- **`mock_table(df, types = NULL)`**, exported, returns a
  `querytest_mock_table`: a list holding the data frame as `rows` and the
  types as `types`. A value of `mocks` may be a data frame or a
  `mock_table()`, so only the mocks that need types are wrapped, and the
  docs keep presenting plain data frames as the normal case. The name is the
  same in both packages; `mock()` was rejected because it clashes with
  `mockery::mock()` here and `unittest.mock` in Python. Building one needs
  no Python: `types` is matched to the columns, and its type strings parsed,
  when the mock is used.
- **`types` is always a `list()`.** A named character vector, the other
  shape a `schemas` entry took, is refused with a
  `querytest_schema_type_error` that prints the `list()` to write, with the
  caller's own names and types. `c()` cannot hold a `querytest_type()`: it
  refuses one that comes first (ADR 0003), but turns one that does not into
  a plain string, read in the dialect, without a word. Requiring a list
  removes that silent case. One like it is left:
  `c(types, placed = querytest_type("DATE"))`, where `types` is a list, gives
  a list holding the plain string, which R cannot tell from one the user
  wrote. `?querytest_type` says to join two lists instead. Each entry is a single non-blank string or a
  `querytest_type()`; an unnamed entry is a `querytest_mock_shape_error`, a
  repeated name a `querytest_invalid_schemas_error`, as Python raises for a
  bad column name and for two names that are one column.
- **The data frame decides the columns.** A `types` entry for a column the
  data frame lacks is ignored, and `analyze()` lists it in `ignored_types`
  (Python's `RewritePlan.ignored_types`, keyed the same way) and prints it.
  A data frame with no rows and no columns takes them all from `types`, in
  order. A data frame with columns and no rows keeps its own columns: R
  knows a zero-row data frame's columns, where Python's empty list of rows
  has none. So `types` entries for other columns are ignored there too, and
  its columns are still typed from their R classes. A data frame with rows
  and no columns has no column for `types` to type, as rows of empty dicts
  have none in Python: every name is ignored, and rendering it is a
  `querytest_mock_shape_error`, as there.
- **A `types` name matches a column by Python's rule**: the same spelling,
  then the source dialect's folding of a bare name, then the column whose
  exact name it is. R does not reimplement it, and neither does the bridge.
  The bridge calls `querytest.mocks.link_types`, which returns the name that
  types each column and the names that type none, with no types involved, and
  raises Python's `InvalidSchemasError` for two names of which only one could
  apply. Python's own `analyze()` goes through it, so the two cannot
  disagree. R passes the data frame's column names, with rows or without; an
  empty list for a data frame with rows and no columns; and `NULL`, Python's
  `None`, for one with neither, whose columns are the names.
- **R sends the types keyed by the data frame's column names**: the user's
  for the columns they type, and those inferred from R classes for the rest,
  in the data frame's order. querytest-py then links each to the column of
  the same name, and an empty mock's columns are the data frame's, as
  written, in its order. A mock with no rows and no columns sends its
  `types` as written. Ignored entries never reach Python. Since a mock with
  no rows reaches Python as names alone, two of a zero-row data frame's
  columns that are one column in the dialect (`x` and `X` on DuckDB) are
  refused there; R refuses them first, as a `querytest_mock_shape_error`
  about the columns, where Python's error would name `types` the user never
  wrote. With rows, both are rendered, as in Python.
- **Only the entries that apply are checked**, against sqlglot's parser in
  the source dialect, with R's suggestions; an ignored entry may hold a type
  querytest cannot read, such as a Postgres enum.
- **The safeguards are Python's**, raised by R in R terms when the mock is
  rendered and the query uses it: `types` that types none of a data frame's
  columns is a `querytest_mock_shape_error` (in `table` and `columns`, the
  mock key and the names); an entirely-`NA` logical column is a
  `querytest_missing_schema_error` whose message prints
  `mocks = list(<key> = mock_table(df, types = list(<column> = "<TYPE>")))`
  and names an ignored `types` entry spelled nearly like the column. A near
  miss is never raised on its own.
- **`schemas` is removed** from `run_mocked()`, `render_mocked()`,
  `analyze()` and `expect_query_result()`, with no deprecation period, as
  ADR 0002 has it for removed arguments. Passing it, even `NULL`, by name or
  as `analyze()`'s fourth argument (`analyze()` gains a `...` for that
  alone), is a `querytest_invalid_argument_error` with `argument` `"schemas"`
  whose message says to write `mock_table(df, types = ...)`.
- **`querytest_unused_schema_error` and `plan$unused_schemas` are removed.**
  `querytest_invalid_schemas_error` stays, for a malformed `types` and as
  the second class of every `querytest_schema_type_error`, as Python keeps
  `InvalidSchemasError`. `querytest_mock_key_error` now concerns `mocks`
  keys only.
- **`strict` governs mocks only.** A list of types for many tables needs no
  flag: it is looked up per mock, `mock_table(df, types = registry[["t"]])`.

## Consequences

- Breaking for every caller of `schemas`. Each entry moves onto the mock of
  the same table.
- The R package needs Python querytest 0.4.0 or later, the first release
  with `mock_table()`.
- A misspelled `types` name for a column that has values is ignored, and
  the column's type inferred, unless no other name matches either. This is
  the price of passing a registry entry whole; `ignored_types` keeps it
  visible.
- A misspelled table name in a registry lookup, `registry[["ordrs"]]`, is
  `NULL` in R, which means no types, so nothing reports it; Python's dict
  raises a `KeyError`. `?mock_table` says to check the name.
- With a whole registry entry, a mock with no rows and no columns has every
  column of the table, while a data frame with columns, with or without
  rows, has only its own.
- **The bridge relies on two functions outside Python querytest's user
  API**: `querytest.mocks.link_types`, and
  `querytest.matching.normalize_column` for the zero-row check above.
  querytest-py's ADR 0012 makes them a contract with this bridge: what they
  take, return and raise changes incompatibly only in a minor release, and
  its tests pin it. The bridge keeps to its terms: it reads the result by
  field name, since fields may be added, and stores no pairing, since the
  folding is the installed sqlglot's.
- There is no fallback for a querytest without them. The version check lets
  through a build from source that already carries the number 0.4.0, and
  only warns for 0.5.0, so when the bridge needs one of the two it checks
  that it is there and takes these arguments. If not, the error is a
  `querytest_python_version_error` with the installed version and the range
  needed; a query that needs neither still runs. A `TypeError` or
  `ValueError` the functions raise themselves means that R sent something
  wrong, and stays a `querytest_python_error`.
- One private dependency is left, and it has nothing to do with types:
  `RewritePlan._render_collapsed`, for the SQL in the message of a failed
  `expect_query_result()` (querytest-r#79). Python promises nothing about
  it. The bridge looks it up by name and shows the full SQL if it is missing
  or fails, so a change there makes a failure message longer and breaks
  nothing else. This package's tests expect the short form, and would fail.
- Shared mock tables under `strict = TRUE` (querytest-r#95) are a separate
  decision, not addressed here.
