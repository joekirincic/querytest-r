# Attach column types to a mock's rows

Most mocks need no types: a column's SQL type comes from its values, or
from its R class (see "Mocks and types" in
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md)).
Wrap a data frame in `mock_table()` only for a column whose type cannot
be inferred (an entirely-`NA` logical column), for an exact type
(`DECIMAL(12, 2)`, `TIMESTAMPTZ`, `VARCHAR(10)`), or for an empty mock
whose columns are to come from `types`.

## Usage

``` r
mock_table(df, types = NULL)
```

## Arguments

- df:

  The mock's rows: a data frame (tibbles and data.tables work too), as
  for a value of `mocks`. It may have no rows, or, with no rows and
  `types` giving the columns, no columns either.

- types:

  Column types, as a named [`list()`](https://rdrr.io/r/base/list.html)
  with one entry per column: a type string read in the query's
  `source_dialect`, such as `"DECIMAL(18, 2)"`, `"TIMESTAMPTZ"`,
  `"INT[]"` or `"STRUCT(a INT)"` (rendered as written, any case), or a
  [`querytest_type()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_type.md),
  which names a type the same way in every dialect. A character vector,
  as [`c()`](https://rdrr.io/r/base/c.html) makes, is an error that
  shows the [`list()`](https://rdrr.io/r/base/list.html) to write; see
  [`querytest_type()`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_type.md)
  for why. A bare `"DECIMAL"` takes the engine's default precision,
  which on DuckDB is `DECIMAL(18,3)` and rounds `0.0001` to `0`: give
  the precision and scale for money.

## Value

A `querytest_mock_table`, to use as a value of `mocks`: a list holding
the data frame as `rows` and the types as `types`.

## Details

Use the result as a value of `mocks`, beside plain data frames:

    run_mocked(
      sql,
      mocks = list(
        "crm.customers" = customers,
        "sales.orders"  = mock_table(orders, types = list(amount = "DECIMAL(12, 2)"))
      ),
      source_dialect = "postgres"
    )

## Which columns `types` types

The data frame decides which columns the mock has. `types` gives types
for those columns, and its entries for other columns are ignored, so the
types of a whole table can be passed for a mock that fills in only a few
of its columns.
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
lists the ignored names in `ignored_types`.

A `types` name types the column the query would resolve it to in the
source dialect. In order of preference, a name matches:

1.  the column written the same way;

2.  the column the name resolves to when read bare, folded as the
    dialect folds column names: on Postgres `Amount` is `amount`, on
    Snowflake `AMOUNT` is `amount`, and on MySQL, Doris, StarRocks and
    SingleStore, whose column names ignore case, any spelling matches. A
    name written in double quotes, `'"Amount"'`, keeps its case where
    the dialect keeps a quoted name's case;

3.  the column whose exact name it is, as `information_schema` lists
    names: on Postgres `createdAt` types the column `'"createdAt"'`.

Each name types at most one column, and each column takes at most one
name. Two names of which only one could apply (`x` and `X` on DuckDB)
are a `querytest_invalid_schemas_error`.

## When a type is wrong or missing

Two mistakes are errors only when a query that reads the mock is
rendered (by
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md),
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md),
[`to_sql()`](https://joekirincic.github.io/querytest-r/dev/reference/to_sql.md)
or
[`expect_query_result()`](https://joekirincic.github.io/querytest-r/dev/reference/expect_query_result.md)):

- `types` names none of the data frame's columns: a
  `querytest_mock_shape_error`, since they are most likely another
  table's types.
  [`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
  lists the names in `ignored_types` instead.

- An entirely-`NA` logical column has no type: a
  `querytest_missing_schema_error`, which names a `types` entry spelled
  nearly like the column, if there is one.

A type string that is not a SQL type in the source dialect is a
`querytest_schema_type_error` wherever the mock is used,
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md)
and
[`translation_gaps()`](https://joekirincic.github.io/querytest-r/dev/reference/translation_gaps.md)
included. Only the entries that apply to a column are read, so an
ignored one may hold a type querytest cannot read, such as a Postgres
enum.

## Empty mocks

For a table with no rows, a data frame that has its columns is enough,
such as `orders[0, ]` or
`data.frame(id = integer(), status = character())`. It keeps its own
columns, typed from their R classes where `types` does not type them.

[`data.frame()`](https://rdrr.io/r/base/data.frame.html), with neither
rows nor columns, takes its columns from `types`, all of them, in order:
`mock_table(data.frame(), types = list(id = "INT", status = "TEXT"))`.

Two shapes are a `querytest_mock_shape_error`:

- No rows, and two columns that are one column in the source dialect,
  such as `x` and `X` on DuckDB. (With even one row both are rendered,
  and DuckDB returns the second as `X_1`.)

- Rows but no columns, such as `data.frame(row.names = 1:3)`, with
  `types`: there is no column to type. As above, this one is raised when
  the mock is rendered.

## Types for many tables

To keep the column types of many tables in one place, make a list of
`types` lists and look each mock up in it:

    warehouse <- list(
      "sales.orders" = list(id = "BIGINT", amount = "DECIMAL(12, 2)", status = "TEXT")
    )
    mock_table(orders, types = warehouse[["sales.orders"]])

Check the spelling of the table name: R gives `NULL` for a name the list
does not have, and `types = NULL` means no types.

## See also

Other querytest API:
[`analyze()`](https://joekirincic.github.io/querytest-r/dev/reference/analyze.md),
[`dialects`](https://joekirincic.github.io/querytest-r/dev/reference/dialects.md),
[`querytest_error`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_error.md),
[`querytest_options`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_options.md),
[`querytest_warning`](https://joekirincic.github.io/querytest-r/dev/reference/querytest_warning.md),
[`render_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/render_mocked.md),
[`run_mocked()`](https://joekirincic.github.io/querytest-r/dev/reference/run_mocked.md)

## Examples

``` r
mock_table(
  data.frame(id = 1:2, amount = c("10.50", "5")),
  types = list(amount = "DECIMAL(12, 2)")
)
#> <querytest_mock_table> 2 rows, 2 columns
#>   types = list(amount = "DECIMAL(12, 2)")
#>   id amount
#> 1  1  10.50
#> 2  2      5
orders <- data.frame(customer = c(1L, 1L), amount = c("10.50", "5"))
run_mocked(
  "SELECT customer, SUM(amount) AS total FROM orders GROUP BY customer",
  list(orders = mock_table(orders, types = list(amount = "DECIMAL(12, 2)"))),
  "postgres"
)
#>   customer total
#> 1        1  15.5
```
