"""Bridge between the querytest R package and the querytest Python package.

This module is transport only. R has already validated and typed every mock
column; here we (1) zip columns into the row dicts querytest expects, (2) wrap
a mock that has column types in ``mock_table``, passing its type strings
through as written, and (3) catch every exception so it crosses back to R as
plain data rather than a Python object.

Every public function returns ``{"ok": True, "value": ...}`` or
``{"ok": False, "error_class": ..., "message": ..., "traceback": ...,
"argument": ...}`` (``argument`` is that of MockKeyError or
InvalidArgumentError).

A successful result also carries ``"warnings"``: the querytest warnings the
call raised (``LargeMockWarning``), as ``{"class": ..., "message": ...}``, so
R can signal them as its own classed warnings. On Python's stderr, R could
neither catch nor test them.

Translation gaps come from querytest itself (``RewritePlan.translation_gaps``),
which since 0.2.0 includes sqlglot's "unsupported" messages. Anything sqlglot
still logs is kept off Python's stderr and discarded: it is not a gap.
"""

from __future__ import annotations

import contextlib as _contextlib
import datetime as _dt
import logging as _logging
import re as _re
import traceback as _tb
import warnings as _warnings
from importlib import metadata as _metadata
from typing import Any

import querytest as _qt
from querytest import QuerytestError, UnfaithfulTranslationError
from sqlglot import exp as _exp

_ANSI = _re.compile(r"\x1b\[[0-9;]*m")

# querytest's own warning classes, reported to R. Looked up by name: a
# querytest 0.2.0 built before a class existed simply never raises it.
_REPORTED_WARNINGS = tuple(
    cls
    for cls in (getattr(_qt, name, None) for name in ("LargeMockWarning",))
    if cls is not None
)



def _type_enum(module):
    """querytest's enum of SQL type names: `QueryTestType` from the release
    after 0.2.0, `SqlglotType` in 0.2.0 (querytest-py#58 renamed it). R asks
    for querytest>=0.4.0, which has the new name; the old one is still found."""
    for name in ("QueryTestType", "SqlglotType"):
        enum = getattr(module, name, None)
        if enum is not None:
            return enum
    raise ImportError("querytest has neither QueryTestType nor SqlglotType")


_TYPES = _type_enum(_qt)

_DECODERS = {
    "date": _dt.date.fromisoformat,
    "datetime": _dt.datetime.fromisoformat,
    "int64": int,
}


def _as_list(x: Any) -> list:
    # reticulate turns a length-1 R vector into a scalar; R always sends lists,
    # but be defensive so a stray scalar never becomes a one-row surprise.
    return x if isinstance(x, list) else [x]


def _rows(columns: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Zip R's column payload into querytest's list-of-row-dicts."""
    names = [c["name"] for c in columns]
    values = []
    for c in columns:
        col = _as_list(c["values"])
        decode = _DECODERS.get(c["kind"])
        if decode is not None:
            col = [None if v is None else decode(v) for v in col]
        values.append(col)
    return [dict(zip(names, row)) for row in zip(*values)]


def _types(payload: Any) -> dict[str, Any]:
    # Type strings go to querytest as the user wrote them; it parses them in
    # the source dialect and renders them verbatim (querytest-r#27).
    # A querytest_type() arrives as {"querytest_type": name}: querytest's enum
    # member of that name, which no dialect reads (querytest-r#57).
    return {
        col: _TYPES[t["querytest_type"]] if isinstance(t, dict) else t
        for col, t in dict(payload).items()
    }


def _mocks(payload: Any, types: Any = None) -> dict[str, Any]:
    """The mocks for querytest: each mock's rows, wrapped in `mock_table` when
    R sends column types for it (querytest-r#107). R has already matched the
    types to the data frame's columns, so they are keyed by its column names,
    or, for a mock with no columns, are its columns."""
    if not payload:  # an empty R list() arrives as [] rather than {}
        return {}
    types = dict(types) if types else {}
    out = {}
    for name, cols in payload.items():
        rows = _rows(_as_list(cols))
        t = types.get(name)
        out[name] = _qt.mock_table(rows, types=_types(t)) if t else rows
    return out


@_contextlib.contextmanager
def _quiet_sqlglot():
    """Swallow what sqlglot logs inside the block. A handler on the "sqlglot"
    logger stops logging's last-resort handler printing it to stderr, where R
    can neither see, test nor suppress it (querytest-r#37). querytest 0.2.0
    returns sqlglot's translation messages as gaps instead of logging them, so
    what is left here (a same-dialect render, say) is not a gap."""
    handler = _logging.NullHandler()
    logger = _logging.getLogger("sqlglot")
    logger.addHandler(handler)
    try:
        yield
    finally:
        logger.removeHandler(handler)


def _call(fn, *args, _dialect=None, **kwargs) -> dict[str, Any]:
    show = _warnings.showwarning
    with _quiet_sqlglot(), _warnings.catch_warnings(record=True) as caught:
        for cls in _REPORTED_WARNINGS:
            # Every occurrence, not once per source line: each call from R
            # should report its own.
            _warnings.simplefilter("always", cls)
        result = _call_inner(fn, *args, **kwargs)
    if not result["ok"] and result["error_class"] in _PARSE_ERRORS:
        result["message"] = _parse_message(result["message"], _dialect)
    reported = []
    for w in caught:
        if isinstance(w.message, _REPORTED_WARNINGS):
            reported.append(
                {"class": type(w.message).__name__, "message": str(w.message)}
            )
        else:  # not querytest's: show it as Python would have
            show(w.message, w.category, w.filename, w.lineno)
    if result["ok"]:
        result["warnings"] = reported
    return result


# querytest-py after 0.2.0 raises its own ParseError for SQL it cannot
# parse, worded "`sql` could not be parsed as <dialect> SQL: <sqlglot's
# message>"; 0.2.0 lets sqlglot's ParseError or TokenError through bare.
# Both reach R in the newer wording (querytest-r#49).
_PARSE_ERRORS = ("ParseError", "TokenError")
_PARSE_PREFIX = "`sql` could not be parsed as "


def _parse_message(message, dialect):
    if dialect is None or message.startswith(_PARSE_PREFIX):
        return message
    return f"{_PARSE_PREFIX}{dialect} SQL: {message}"


def _call_inner(fn, *args, **kwargs) -> dict[str, Any]:
    try:
        return {"ok": True, "value": fn(*args, **kwargs)}
    except QuerytestError as e:
        return {
            "ok": False,
            "error_class": type(e).__name__,
            "message": _ANSI.sub("", str(e)),
            "traceback": "",
            "argument": getattr(e, "argument", None),
        }
    except Exception as e:  # sqlglot parse errors, and bugs in this bridge
        return {
            "ok": False,
            "error_class": type(e).__name__,
            "message": _ANSI.sub("", str(e)),
            "traceback": _tb.format_exc(),
        }


def _analyze(sql, mocks, source_dialect, types):
    plan = _qt.analyze(sql, _mocks(mocks, types), source_dialect)
    return {
        "mocked": sorted(plan.mocked),
        "passthrough": sorted(plan.passthrough),
        "unused_mocks": sorted(plan.unused_mocks),
        "cte_names": list(plan.cte_names),
    }


def analyze(sql, mocks, source_dialect, types=None):
    return _call(_analyze, sql, mocks, source_dialect, types,
                 _dialect=source_dialect)


def _collapsed_sql(plan, target_dialect, select_cte):
    """The statement pretty-printed with each mock CTE written as
    ``<name> AS (<N mock rows>)``, as querytest's assert_query_result shows
    it when it fails (querytest-py#75, querytest-r#79); None if it can't be
    had.

    querytest has no public API for this text. It is the private
    ``RewritePlan._render_collapsed`` of querytest 0.4.0, called as
    assert_query_result calls it. It is looked up by name and any error is
    caught, so a querytest where it was renamed or changed gives None and
    the caller shows the full SQL instead of failing inside a failure
    message. The R tests expect the collapsed text, so such a change fails
    them rather than passing unnoticed."""
    collapse = getattr(plan, "_render_collapsed", None)
    if collapse is None:
        return None
    try:
        sql = collapse(target_dialect, select_cte)
    except Exception:
        return None
    return sql if isinstance(sql, str) else None


def _render(sql, mocks, source_dialect, target_dialect, types,
            strict_translation, select_cte, pretty=False, collapse_mocks=False):
    # querytest's render_mocked() is analyze -> strict check -> to_sql ->
    # translation check. The strict check is R's: it runs, with suggestions,
    # in the pre-render analysis (R/prepare.R) before this is called. One plan
    # then yields both the SQL and the gaps (memoized). Only analyze(),
    # RewritePlan.to_sql() and RewritePlan.translation_gaps() are used, with
    # the dialect passed by position.
    #
    # `collapse_mocks` is for expect_query_result()'s failure message: the
    # query has run, so its gaps were reported then and none are returned.
    # The SQL is pretty-printed with each mock CTE collapsed to one line, or,
    # if querytest can't do that, rendered in full as asked. "collapsed" says
    # whether mock rows were left out.
    plan = _qt.analyze(sql, _mocks(mocks, types), source_dialect)
    if collapse_mocks:
        collapsed = _collapsed_sql(plan, target_dialect, select_cte)
        if collapsed is not None:
            return {
                "sql": collapsed,
                "passthrough": sorted(plan.passthrough),
                "collapsed": bool(plan.mocked),
            }
    rendered = plan.to_sql(target_dialect, select_cte=select_cte, pretty=pretty)
    gaps = sorted(plan.translation_gaps(target_dialect))
    if strict_translation and gaps:
        # querytest's own wording for its strict-translation error.
        raise UnfaithfulTranslationError(
            "strict translation: constructs not provably faithful to "
            f"{target_dialect or source_dialect}: " + "; ".join(gaps)
        )
    return {
        "sql": rendered,
        "passthrough": sorted(plan.passthrough),
        "gaps": gaps,
        "collapsed": False,
    }


def render(sql, mocks, source_dialect, target_dialect=None, types=None,
           strict_translation=False, select_cte=None, pretty=False,
           collapse_mocks=False):
    return _call(_render, sql, mocks, source_dialect, target_dialect, types,
                 strict_translation, select_cte, pretty, collapse_mocks,
                 _dialect=source_dialect)


def _gaps(sql, mocks, source_dialect, types, target_dialect):
    plan = _qt.analyze(sql, _mocks(mocks, types), source_dialect)
    return sorted(plan.translation_gaps(target_dialect))


def translation_gaps(sql, mocks, source_dialect, types=None, target_dialect=None):
    return _call(_gaps, sql, mocks, source_dialect, types, target_dialect,
                 _dialect=source_dialect)


def type_names() -> list[str]:
    return [t.name for t in _TYPES]


def resolve_types(names, dialect):
    """Whether each user-written type string is a SQL type in `dialect`, by
    the rule querytest applies to `types` strings: sqlglot's own type parser
    accepts it. Parameterized and nested types (DECIMAL(18, 2), INT[],
    STRUCT<a INT>) and aliases (INTEGER, character varying) all pass. The
    strings themselves go to querytest unchanged (querytest-r#27)."""
    out = {}
    for name in _as_list(names):
        try:
            ok = bool(name.strip()) and _exp.DataType.build(name, dialect=dialect) is not None
        except Exception:
            ok = False
        out[name] = ok
    return out


def version() -> str:
    return _metadata.version("querytest")


def dialect_error(name):
    """The parser's message for a dialect string whose settings it rejects,
    such as "duckdb, bogus = 1", or None."""
    from sqlglot.dialects.dialect import Dialect

    try:
        Dialect.get_or_raise(name)
    except Exception as e:
        return str(e)
    return None


def dialects() -> list[str]:
    """The dialect names the installed sqlglot accepts (querytest-r#34)."""
    from sqlglot.dialects.dialect import Dialect

    return sorted(name for name in Dialect.classes if name)


def _key_for(name, dialect):
    """A mock key that normalizes to the normalized table name `name`: `name`
    itself when it round-trips, otherwise every part quoted (so a quoted,
    case-sensitive table such as "Orders" gets the key '"Orders"')."""
    from querytest.matching import normalize_key

    try:
        if normalize_key(name, dialect) == name:
            return name
    except Exception:
        pass
    return ".".join(
        _exp.to_identifier(part, quoted=True).sql(dialect=dialect)
        for part in name.split(".")
    )


def _match_tables(sql, mock_keys, dialect):
    from querytest.matching import normalize_key

    mock_keys = _as_list(mock_keys) if mock_keys else []
    # Keys only: querytest validates every mocks key here (MockKeyError for
    # a malformed or duplicate-normalizing one).
    plan = _qt.analyze(sql, {k: [] for k in mock_keys}, dialect)
    passthrough = sorted(plan.passthrough)
    return {
        "mock_keys": [normalize_key(k, dialect) for k in mock_keys],
        "mocked": sorted(plan.mocked),
        "passthrough": passthrough,
        "unused_mocks": sorted(plan.unused_mocks),
        "passthrough_keys": {p: _key_for(p, dialect) for p in passthrough},
    }


def match_tables(sql, mock_keys, dialect):
    """The pre-render analysis R uses to check its inputs (querytest-r#31,
    #32, #35): normalized mock keys, which tables were mocked or passed
    through, and a writable mock key for each passthrough table. Only the
    keys cross: the rows are not needed to match tables."""
    return _call(_match_tables, sql, mock_keys, dialect, _dialect=dialect)


def _link_types(columns, names, dialect):
    """Which `types` name types which column: querytest's own rule, the
    order of preference in `querytest.mocks.match_types`, which returns the
    columns and ignored names but not the link between them. Each name links
    to at most one column and each column to at most one name, the earlier
    names and columns first."""
    from querytest.matching import normalize_column, normalize_quoted_column

    bare = {n: normalize_column(n, dialect) for n in names}
    quoted = {n: normalize_quoted_column(n, dialect) for n in names}
    resolved = {c: normalize_column(c, dialect) for c in columns}
    links = (
        lambda n, c: n == c,
        lambda n, c: bare[n] == resolved[c],
        lambda n, c: quoted[n] == resolved[c],
    )
    applied = {}  # column -> name
    for link in links:
        for name in names:
            if name in applied.values():
                continue
            for column in columns:
                if column not in applied and link(name, column):
                    applied[column] = name
                    break
    return applied


def _match_types(label, columns, names, dialect):
    from querytest.mocks import match_types

    columns = _as_list(columns) if columns else []
    names = _as_list(names) if names else []
    # querytest's matching, run on a stand-in row with the data frame's
    # columns, so that a data frame with no rows has its own columns too: the
    # rows decide the columns. The types are stand-ins as well: R checks each
    # type that applies itself, with suggestions. This raises querytest's own
    # InvalidSchemasError for two names of which only one could apply.
    placeholder = next(iter(_TYPES))
    rows = [dict.fromkeys(columns)] if columns else []
    matched = match_types(label, rows, dict.fromkeys(names, placeholder), dialect)
    if not columns:  # a mock with no columns takes them all from `types`
        return {"applied": {n: n for n in names}, "ignored": []}
    applied = _link_types(columns, names, dialect)
    if set(applied) != set(matched.schema) or set(applied.values()) & set(
        matched.ignored
    ):
        raise RuntimeError(
            f"the bridge matched the `types` of mock {label!r} to its columns "
            "differently from querytest; this is a bug in the R package"
        )
    return {
        "applied": {c: applied[c] for c in columns if c in applied},
        "ignored": list(matched.ignored),
    }


def _fold_columns(columns, dialect):
    from querytest.matching import normalize_column

    return [normalize_column(c, dialect) for c in (_as_list(columns) if columns else [])]


def fold_columns(columns, dialect):
    """Each mock column name as querytest resolves it in `dialect`, as for
    the columns of a mock with no rows: two that fold alike are one column."""
    return _call(_fold_columns, columns, dialect, _dialect=dialect)


def match_types(label, columns, names, dialect):
    """For a mock with `types` (querytest-r#107): which column of the data
    frame each `types` name types, by querytest's rule, as `applied` (column
    -> name, in column order), and the names that type no column, as
    `ignored`. With no columns, every name is a column."""
    return _call(_match_types, label, columns, names, dialect, _dialect=dialect)
