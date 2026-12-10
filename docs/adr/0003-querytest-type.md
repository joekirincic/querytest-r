# 3. querytest_type(): a dialect-free schema type in R

Date: 2026-12-10

Status: accepted

## Context

A `schemas` entry in Python querytest is a type string, read in the source
dialect, or a `QueryTestType` member (`SqlglotType` in 0.2.0), which names a
type with no dialect and no parameters. R took only strings
(querytest-r#57). Python also took a sqlglot `DataType` object; it no longer
does, so nothing named after sqlglot is left in either API.

## Decision

- R exports a function, `querytest_type(name)`, not an object of enum
  members: the owner prefers a call in R where Python writes a member. The
  names and their meaning are Python's: the installed querytest's enum, any
  case accepted, one name per call, no parameters.
- A table's schema stays a named character vector when it holds only
  strings, and becomes a named list when it holds a `querytest_type()`.
  `c()` strips the class, which would turn the type silently back into a
  dialect-read string, so a `c()` that starts with one is an error that says
  to use `list()`.
- The name is checked when the schema is used, against the installed
  Python package's names, with suggestions. Building one needs no Python.
- Messages for a bad type name `querytest_type()` where Python names a
  `QueryTestType` member.

## Consequences

- With BigQuery as the source, `"TIMESTAMP"` is an instant and
  `querytest_type("TIMESTAMP")` a plain timestamp, in R as in Python.
- A `c()` that does not start with a `querytest_type()` still strips it
  without a word; the help page says to use `list()`.
- Inside the R pipeline the type travels as a marker string, and the bridge
  turns it into the enum member, under either of its Python names.
