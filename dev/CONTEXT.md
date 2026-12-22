# Context: querytest (R)

querytest unit-tests SQL by replacing real-table references with CTEs
built from mock data supplied as R data frames. The rewrite is done by
the Python package querytest through reticulate; the rewritten query
runs in R over DBI. This file is the glossary: the words code, tests,
issues and docs should use. The Python package’s `CONTEXT.md` defines
the rewrite’s own terms (mock, passthrough table, rewrite plan, selected
CTE); the R package uses them as defined there.

## Dialects

**Source dialect** (`source_dialect`): the sqlglot dialect the query
under test is written in. Never guessed: an argument, or the
`querytest.source_dialect` option.

**Target dialect**: the dialect the rewritten query is rendered in. Only
[`to_sql()`](https://joekirincic.github.io/querytest-r/dev/reference/to_sql.md)
and
[`translation_gaps()`](https://joekirincic.github.io/querytest-r/dev/reference/translation_gaps.md)
take it as an argument (`target_dialect`);
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
always renders in the source dialect.

**Connection-decided target**: the target dialect
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
works out from its connection. DuckDB for no connection (the **default
connection**, a fresh in-memory DuckDB database) or a DuckDB one, SQLite
for an RSQLite one, and the source dialect for any other. See
`docs/adr/0001-the-connection-decides-the-target-dialect.md`. The
default connection’s session time zone is UTC wherever DuckDB’s ICU
extension is involved, as in Python.

**Translation**: rendering a query in a target dialect other than its
source dialect. Done by sqlglot, with querytest’s fixes where sqlglot’s
output would change the query’s meaning.
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
never translates.

**Translation gap**: a construct that translation may not render
faithfully. Reported by
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)
as one `querytest_translation_gap_warning` per call (Python’s
`TranslationGapWarning`), or a `querytest_unfaithful_translation_error`
with `strict_translation = TRUE`; listed by
[`translation_gaps()`](https://joekirincic.github.io/querytest-r/dev/reference/translation_gaps.md).
[`to_sql()`](https://joekirincic.github.io/querytest-r/dev/reference/to_sql.md)
does not report them: there the translation was asked for. A render in
the source dialect has none.

*Avoid*: “transpile” for what
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)
does.

## Column types

**Mock table**
([`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)):
a mock’s data frame with types for some or all of its columns, given as
a value of `mocks` where a column needs a type its values and R class
cannot give. Python’s `MockTable`. Most mocks are plain data frames. See
`docs/adr/0005-types-travel-with-their-mock.md`.

**Types** (`types`): a mock table’s column types, a named
[`list()`](https://rdrr.io/r/base/list.html) with one entry per column:
a type string, read in the source dialect, or a
[`querytest_type()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_type.md),
which names a type with no dialect and no parameters (Python’s
`QueryTestType` member; see `docs/adr/0003-querytest-type.md`). The data
frame decides the columns; a `types` name matches a column as the source
dialect folds column names.

**Ignored types**: `types` names that match no column of their mock’s
data frame. Not an error;
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
lists them in `ignored_types`.

*Avoid*: “schemas”, “schema entry” for these. `schemas` is a removed
argument. The condition classes `querytest_missing_schema_error`,
`querytest_schema_type_error` and `querytest_invalid_schemas_error` keep
their names, after Python’s exceptions.

## Parity

**Parity**: the R and Python public APIs are meant to be identical in
function names, argument names, order and defaults, conditions, and the
text a user would match on, each in its language’s idiom. Where they
differ, one of them is wrong, unless the difference is recorded as
deliberate. The connection argument is `connection` in both, not DBI’s
`con`. See `docs/adr/0002-parity-names-and-renamed-arguments.md`.

**Removed argument**: an argument or option that was renamed or removed.
It is never ignored or taken for a typo: it fails with a
`querytest_invalid_argument_error` that names what replaced it.
