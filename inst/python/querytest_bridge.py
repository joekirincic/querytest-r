"""Bridge between the querytest R package and the querytest Python package.

This module is transport only. R has already validated and typed every mock
column; here we (1) zip columns into the row dicts querytest expects, (2) turn
schema type names into ``SqlglotType`` members, and (3) catch every exception
so it crosses back to R as plain data rather than a Python object.

Every public function returns ``{"ok": True, "value": ...}`` or
``{"ok": False, "error_class": ..., "message": ..., "traceback": ...}``, and
either one carries ``"warnings"``: the distinct messages sqlglot logged during
the call, in order.
"""

from __future__ import annotations

import datetime as _dt
import logging as _logging
import re as _re
import traceback as _tb
from importlib import metadata as _metadata
from typing import Any

import querytest as _qt
from querytest import QuerytestError, SqlglotType
from sqlglot import exp as _exp

_ANSI = _re.compile(r"\x1b\[[0-9;]*m")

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


def _schemas(payload: Any) -> dict[str, dict[str, SqlglotType]] | None:
    if not payload:
        return None
    return {
        table: {col: SqlglotType[type_name] for col, type_name in cols.items()}
        for table, cols in payload.items()
    }


class _Collect(_logging.Handler):
    """Collects sqlglot's log records (its "unsupported" translation warnings)
    so they cross to R as data instead of going to Python's stderr, where R
    can neither see, test nor suppress them (querytest-r#37)."""

    def __init__(self) -> None:
        super().__init__(level=_logging.WARNING)
        self.messages: list[str] = []

    def emit(self, record: _logging.LogRecord) -> None:
        msg = record.getMessage()
        if msg not in self.messages:  # sqlglot may render, and warn, twice
            self.messages.append(msg)


def _call(fn, *args, **kwargs) -> dict[str, Any]:
    # A handler on the "sqlglot" logger also stops logging's last-resort
    # handler from printing the same records to stderr.
    collect = _Collect()
    logger = _logging.getLogger("sqlglot")
    logger.addHandler(collect)
    try:
        result = _call_inner(fn, *args, **kwargs)
    finally:
        logger.removeHandler(collect)
    result["warnings"] = collect.messages
    return result


def _call_inner(fn, *args, **kwargs) -> dict[str, Any]:
    try:
        return {"ok": True, "value": fn(*args, **kwargs)}
    except QuerytestError as e:
        return {
            "ok": False,
            "error_class": type(e).__name__,
            "message": str(e),
            "traceback": "",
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
    return _call(_analyze, sql, mocks, source_dialect, schemas)


def _render(sql, mocks, source_dialect, target_dialect, schemas, strict,
            strict_translation, select_cte):
    m, s = _mocks(mocks), _schemas(schemas)
    rendered = _qt.render_mocked(
        sql, m, source_dialect,
        target_dialect=target_dialect, schemas=s, strict=strict,
        strict_translation=strict_translation, select_cte=select_cte,
    )
    # run_mocked() needs passthrough to guard the default connection; the
    # analysis is cheap next to rendering, so recompute rather than thread it.
    plan = _qt.analyze(sql, m, source_dialect, schemas=s)
    return {"sql": rendered, "passthrough": sorted(plan.passthrough)}


def render(sql, mocks, source_dialect, target_dialect=None, schemas=None,
           strict=False, strict_translation=False, select_cte=None):
    return _call(_render, sql, mocks, source_dialect, target_dialect, schemas,
                 strict, strict_translation, select_cte)


def _gaps(sql, mocks, source_dialect, schemas, target_dialect):
    plan = _qt.analyze(sql, _mocks(mocks), source_dialect, schemas=_schemas(schemas))
    return sorted(plan.translation_gaps(target_dialect))


def translation_gaps(sql, mocks, source_dialect, schemas=None, target_dialect=None):
    return _call(_gaps, sql, mocks, source_dialect, schemas, target_dialect)


def type_names() -> list[str]:
    return [t.name for t in SqlglotType]


def resolve_types(names, dialect):
    """Map user-written type names to SqlglotType member names, using
    sqlglot's own type parser so aliases (INTEGER, STRING, TIMESTAMP WITH TIME
    ZONE) work. Each result is a member name, "" for a parameterized type
    (whose parameters SqlglotType would drop), or None for an unknown name."""
    out = {}
    for name in _as_list(names):
        try:
            dt = _exp.DataType.build(name, dialect=dialect)
        except Exception:
            out[name] = None
            continue
        if dt.expressions:
            out[name] = ""
        elif dt.this.name in SqlglotType.__members__:
            out[name] = dt.this.name
        else:
            out[name] = None
    return out


def version() -> str:
    return _metadata.version("querytest")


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
    plan = _qt.analyze(sql, {k: [] for k in mock_keys}, dialect)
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
    return _call(_match_tables, sql, mock_keys, schema_keys, dialect)
