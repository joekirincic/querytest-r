# Name a SQL type for `schemas`, independent of the dialect

A `schemas` entry is usually a type string, such as `"DATE"` or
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

A `querytest_type` object, for `schemas`.

## Details

The two differ where a dialect gives a type name its own meaning. In
BigQuery a `TIMESTAMP` is an instant, so with
`source_dialect = "bigquery"` the string `"TIMESTAMP"` becomes a
`TIMESTAMPTZ` column, while `querytest_type("TIMESTAMP")` stays a plain
`TIMESTAMP`. In most dialects the two agree.

A `querytest_type()` carries no parameters: write `"DECIMAL(18, 2)"` or
`"VARCHAR(10)"` as a string.

## Writing it in `schemas`

Put it in a [`list()`](https://rdrr.io/r/base/list.html), alone or
beside type strings:

    schemas = list(orders = list(id = "INT", placed = querytest_type("DATE")))

Not in [`c()`](https://rdrr.io/r/base/c.html):
[`c()`](https://rdrr.io/r/base/c.html) turns it into a plain string,
which is read in the dialect again. A
[`c()`](https://rdrr.io/r/base/c.html) that starts with one is an error
that says so.

## Type names

The names are those of the installed querytest Python package (and so of
sqlglot, which it takes them from), upper case, one per SQL type, such
as `"INT"`, `"BIGINT"`, `"DOUBLE"`, `"DECIMAL"`, `"VARCHAR"`, `"TEXT"`,
`"BOOLEAN"`, `"DATE"`, `"TIME"`, `"TIMESTAMP"`, `"TIMESTAMPTZ"`,
`"INTERVAL"`, `"JSON"`, `"UUID"` and `"ARRAY"`. Any case is accepted. A
name is checked when the schema is used, not when `querytest_type()` is
called, so building one needs no Python; an unknown name is then a
`querytest_schema_type_error` that suggests the nearest names.

## Examples

``` r
querytest_type("DATE")
#> querytest_type("DATE")
render_mocked(
  "SELECT placed FROM orders",
  list(orders = data.frame(placed = "2024-01-31")),
  "bigquery",
  schemas = list(orders = list(placed = querytest_type("TIMESTAMP")))
)
#> [1] "WITH __qt_mock__orders AS (SELECT CAST('2024-01-31' AS DATETIME) AS placed) SELECT placed FROM __qt_mock__orders AS orders"
```
