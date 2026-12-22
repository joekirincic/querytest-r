# Date-time mock types differ from querytest-py

Date: 2026-12-10

Status: accepted

## Context

A mock column with no `schemas` entry takes its type from its R class. A
`POSIXct` (or `POSIXlt`) is an instant, and querytest writes it on the UTC
clock and types it `TIMESTAMP` (querytest-r#24). The public R and Python APIs
are meant to be identical (ADR 0001). querytest-py now types its date-times
without a schema too (querytest-py#41), and types an aware `datetime`, its
counterpart of a `POSIXct`, as `TIMESTAMPTZ`.

## Decision

Keep `TIMESTAMP` for `POSIXct` and `POSIXlt`. This is a deliberate exception
to parity.

Each package picks the type that round-trips through the DuckDB driver it
has. DuckDB's R driver returns a `TIMESTAMP` as a `POSIXct` labelled UTC,
the same instant that went in, so `TIMESTAMP` round-trips in R. DuckDB's
Python driver returns a `TIMESTAMP` as a naive `datetime`, so an aware value
would come back naive and compare unequal; Python uses `TIMESTAMPTZ`, which
comes back aware. querytest-py records the same decision from its side (its ADR 0008).

## Consequences

- The same instant is a `TIMESTAMP` in an R fixture and a `TIMESTAMPTZ` in a
  Python one. `?render_mocked` says so where a user picks a fixture's type.
- A `schemas` entry pins the type in either package, as before. (Amended
  for querytest-r#107: a type given with `mock_table()` does, in both
  packages. See ADR 0005.)
