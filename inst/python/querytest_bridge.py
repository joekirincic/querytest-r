"""Bridge between the querytest R package and the querytest Python package.

This module is transport only. R has already validated and typed every mock
column; here we (1) zip columns into the row dicts querytest expects, (2) pass
schema type strings through as written, and (3) catch every exception
so it crosses back to R as plain data rather than a Python object.

Every public function returns ``{"ok": True, "value": ...}`` or
``{"ok": False, "error_class": ..., "message": ..., "traceback": ...,
"argument": ...}`` (``argument`` is MockKeyError's: "mocks" or "schemas").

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
    for querytest>=0.3.0, which has the new name; the old one is still found."""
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


def _mocks(payload: Any) -> dict[str, list[dict[str, Any]]]:
    if not payload:  # an empty R list() arrives as [] rather than {}
        return {}
    return {name: _rows(_as_list(cols)) for name, cols in payload.items()}


def _schemas(payload: Any) -> dict[str, dict[str, str]] | None:
    # Type strings go to querytest as the user wrote them; it parses them in
    # the source dialect and renders them verbatim (querytest-r#27).
    # A querytest_type() arrives as {"querytest_type": name}: querytest's enum
    # member of that name, which no dialect reads (querytest-r#57).
    if not payload:
        return None
    return {
        table: {
            col: _TYPES[t["querytest_type"]] if isinstance(t, dict) else t
            for col, t in dict(cols).items()
        }
        for table, cols in payload.items()
    }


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


def _analyze(sql, mocks, source_dialect, schemas):
    plan = _qt.analyze(sql, _mocks(mocks), source_dialect, schemas=_schemas(schemas))
    return {
        "mocked": sorted(plan.mocked),
        "passthrough": sorted(plan.passthrough),
        "unused_mocks": sorted(plan.unused_mocks),
        "cte_names": list(plan.cte_names),
    }


def analyze(sql, mocks, source_dialect, schemas=None):
    return _call(_analyze, sql, mocks, source_dialect, schemas,
                 _dialect=source_dialect)


def _render(sql, mocks, source_dialect, target_dialect, schemas,
            strict_translation, select_cte, pretty=False):
    # querytest's render_mocked() is analyze -> strict check -> to_sql ->
    # translation check. The strict check is R's: it runs, with suggestions,
    # in the pre-render analysis (R/prepare.R) before this is called. One plan
    # then yields both the SQL and the gaps (memoized). Only analyze(),
    # RewritePlan.to_sql() and RewritePlan.translation_gaps() are used, with
    # the dialect passed by position, so this works with querytest 0.2.0 and
    # with releases whose render_mocked() no longer takes a target dialect.
    m, s = _mocks(mocks), _schemas(schemas)
    plan = _qt.analyze(sql, m, source_dialect, schemas=s)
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
    }


def render(sql, mocks, source_dialect, target_dialect=None, schemas=None,
           strict_translation=False, select_cte=None, pretty=False):
    return _call(_render, sql, mocks, source_dialect, target_dialect, schemas,
                 strict_translation, select_cte, pretty, _dialect=source_dialect)


def _gaps(sql, mocks, source_dialect, schemas, target_dialect):
    plan = _qt.analyze(sql, _mocks(mocks), source_dialect, schemas=_schemas(schemas))
    return sorted(plan.translation_gaps(target_dialect))


def translation_gaps(sql, mocks, source_dialect, schemas=None, target_dialect=None):
    return _call(_gaps, sql, mocks, source_dialect, schemas, target_dialect,
                 _dialect=source_dialect)


def type_names() -> list[str]:
    return [t.name for t in _TYPES]


def resolve_types(names, dialect):
    """Whether each user-written type string is a SQL type in `dialect`, by
    the rule querytest applies to schema strings: sqlglot's own type parser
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


def _match_tables(sql, mock_keys, schema_keys, dialect):
    from querytest.matching import normalize_key

    mock_keys = _as_list(mock_keys) if mock_keys else []
    schema_keys = _as_list(schema_keys) if schema_keys else []
    # Keys only: querytest validates every mocks and schemas key here
    # (MockKeyError for a malformed or duplicate-normalizing one).
    plan = _qt.analyze(
        sql, {k: [] for k in mock_keys}, dialect,
        schemas={k: {} for k in schema_keys},
    )
    passthrough = sorted(plan.passthrough)
    return {
        "mock_keys": [normalize_key(k, dialect) for k in mock_keys],
        "schema_keys": [normalize_key(k, dialect) for k in schema_keys],
        "mocked": sorted(plan.mocked),
        "passthrough": passthrough,
        "unused_mocks": sorted(plan.unused_mocks),
        "passthrough_keys": {p: _key_for(p, dialect) for p in passthrough},
    }


def match_tables(sql, mock_keys, schema_keys, dialect):
    """The pre-render analysis R uses to check its inputs (querytest-r#31,
    #32, #35): normalized mock and schema keys, which tables were mocked or
    passed through, and a writable mock key for each passthrough table. Only
    the keys cross: the rows are not needed to match tables."""
    return _call(_match_tables, sql, mock_keys, schema_keys, dialect,
                 _dialect=dialect)
