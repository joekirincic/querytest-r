# 2. Parity of names, and how renamed arguments fail

Date: 2026-12-10

Status: accepted

## Context

The R and Python public APIs are meant to be identical: functions,
arguments, defaults, condition classes, and text a user would match on, each
in its language's idiom. Two differences had been kept as R idiom:

- `run_mocked()`'s connection argument was `con`, after DBI, where Python's is
  `connection`; it also came last, where Python puts it before `pretty`. The
  option configuring the default connection was `querytest.con`.
- The translation-gap warning was `querytest_translation_warning`, signalled
  by `to_sql()` as well as `run_mocked()`, with a count in its message and
  the gaps in a field. Python's `TranslationGapWarning` comes only from
  `run_mocked()` and names every gap in its message.

## Decision

- **No naming exceptions for idiom.** The argument is `connection`, between
  `select_cte` and `pretty`, and the option `querytest.connection`
  (querytest-r#56). Idiom decides only how a name is written: snake_case
  condition classes with a `querytest_` prefix for Python's CamelCase
  exceptions, `TRUE` for `True`, `` `connection =` `` for `connection=`.
- **The warning is Python's**, as `querytest_translation_gap_warning`, with
  Python's message word for word and the arguments written the R way. Only
  `run_mocked()` signals it, because only there is the translation implied
  rather than asked for; `to_sql()` is silent, and `translation_gaps()` is
  how to ask (querytest-r#55). Its `gaps` and `dialect` fields stay.
- **A renamed or removed argument or option fails loudly.** The package is
  not on CRAN, so there is no deprecation period, but an old name is never
  ignored and never treated as a typo: `con =` (directly or through
  `expect_query_result()`) and a set `querytest.con` option are each a
  `querytest_invalid_argument_error` whose message names the replacement and
  whose `argument` field names the old name. `removed_arguments` and
  `removed_options` in `R/validate.R` are the one place such names are
  listed.

## Consequences

- Code written for DBI habits (`con = con`) fails at once with the fix in the
  message, rather than running on the default connection.
- A project whose `querytest.con` factory would otherwise silently stop
  being used gets an error on its next `run_mocked()` call, whatever
  connection it passes.
- `strict = TRUE` by default was then the one documented difference in
  defaults. Python querytest has since made it its default too, so there is
  none left.
