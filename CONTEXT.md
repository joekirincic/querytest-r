# Context: querytest (R)

querytest unit-tests SQL by replacing real-table references with CTEs built
from mock data supplied as R data frames. The rewrite is done by the Python
package querytest through reticulate; the rewritten query runs in R over DBI.
This file is the glossary: the words code, tests, issues and docs should use.
The Python package's `CONTEXT.md` defines the rewrite's own terms (mock,
passthrough table, rewrite plan, selected CTE); the R package uses them as
defined there.

## Dialects

**Source dialect** (`source_dialect`): the sqlglot dialect the query under
test is written in. Never guessed: an argument, or the
`querytest.source_dialect` option.

**Target dialect**: the dialect the rewritten query is rendered in. Only
`to_sql()` and `translation_gaps()` take it as an argument
(`target_dialect`); `render_mocked()` always renders in the source dialect.

**Connection-decided target**: the target dialect `run_mocked()` works out
from its connection. DuckDB for no connection (the **default connection**, a
fresh in-memory DuckDB database) or a DuckDB one, SQLite for an RSQLite one,
and the source dialect for any other. See
`docs/adr/0001-the-connection-decides-the-target-dialect.md`.

**Translation**: rendering a query in a target dialect other than its source
dialect. Done by sqlglot, with querytest's fixes where sqlglot's output would
change the query's meaning. `render_mocked()` never translates.

**Translation gap**: a construct that translation may not render faithfully.
Reported as one `querytest_translation_warning` per call, or a
`querytest_unfaithful_translation_error` with `strict_translation = TRUE`;
listed by `translation_gaps()`. A render in the source dialect has none.

_Avoid_: "transpile" for what `render_mocked()` does.

## Parity

**Parity**: the R and Python public APIs are meant to be identical in
function names, argument names, order and defaults, and conditions. A
difference is either documented as deliberate (`con` for Python's
`connection`, which follows DBI; `strict = TRUE` by default, see
`?querytest_options`) or a gap to close.
