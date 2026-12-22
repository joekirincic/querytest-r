# Name a SQL type for `mock_table()`, independent of the dialect

A
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
`types` entry is usually a type string, such as `"DATE"` or
`"DECIMAL(18, 2)"`, read in the query's `source_dialect`.
`querytest_type()` names a type instead: the same type whatever the
dialect. It is the R form of a `QueryTestType` member in Python
querytest (`QueryTestType.DATE` there is `querytest_type("DATE")` here).

## Usage

``` r
querytest_type(name)
```

## Arguments

- name:

  The name of a SQL type, such as `"DATE"`.

## Value

A `querytest_type` object, for the `types` of
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md).

## Details

The two differ where a dialect gives a type name its own meaning. In
BigQuery a `TIMESTAMP` is an instant, so with
`source_dialect = "bigquery"` the string `"TIMESTAMP"` becomes a
`TIMESTAMPTZ` column, while `querytest_type("TIMESTAMP")` stays a plain
`TIMESTAMP`. In most dialects the two agree.

A `querytest_type()` carries no parameters: write `"DECIMAL(18, 2)"` or
`"VARCHAR(10)"` as a string.

## Writing it in `types`

`types` is always a [`list()`](https://rdrr.io/r/base/list.html), so put
it there, alone or beside type strings:

    mock_table(orders, types = list(id = "INT", placed = querytest_type("DATE")))

Not in [`c()`](https://rdrr.io/r/base/c.html), which turns it into a
plain string, read in the dialect again. A
[`c()`](https://rdrr.io/r/base/c.html) that starts with a
`querytest_type()` is an error that says so, and
[`mock_table()`](https://joekirincic.github.io/querytest-r/dev/reference/mock_table.md)
refuses a character vector. To add to a list of types, join two lists,
`c(types, list(placed = querytest_type("DATE")))`:
`c(types, placed = querytest_type("DATE"))` gives a list that holds the
plain string `"DATE"`, which nothing can detect.

## Type names

The names are those of the installed querytest Python package (and so of
sqlglot, which it takes them from), upper case, one per SQL type, such
as `"INT"`, `"BIGINT"`, `"DOUBLE"`, `"DECIMAL"`, `"VARCHAR"`, `"TEXT"`,
`"BOOLEAN"`, `"DATE"`, `"TIME"`, `"TIMESTAMP"`, `"TIMESTAMPTZ"`,
`"INTERVAL"`, `"JSON"`, `"UUID"` and `"ARRAY"`. Any case is accepted. A
name is checked when the mock is used, not when `querytest_type()` is
called, so building one needs no Python; an unknown name is then a
`querytest_schema_type_error` that suggests the nearest names.

## Examples

``` r
querytest_type("DATE")
#> querytest_type("DATE")
render_mocked(
  "SELECT placed FROM orders",
  list(orders = mock_table(
    data.frame(placed = "2024-01-31"),
    types = list(placed = querytest_type("TIMESTAMP"))
  )),
  "bigquery"
)
#> [1] "WITH __qt_mock__orders AS (SELECT CAST('2024-01-31' AS DATETIME) AS placed) SELECT placed FROM __qt_mock__orders AS orders"
```
