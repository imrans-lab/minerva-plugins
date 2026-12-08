"""Bounded, read-only directory discovery for Codetools."""

from __future__ import annotations

import json
import os
from itertools import islice
from pathlib import Path
from typing import Any, TypedDict

from .. import envelope
from ..errors import ToolError
from .paths import expand_and_resolve, validate_dir
from .walker import EXCLUDE_DIRS

_MAX_SCANNED = 10_000
_DEFAULT_LIMIT = 10
_MAX_REPLY_BYTES = 3_000
_MAX_BASE_BYTES = 1_000
_EXCLUDED = EXCLUDE_DIRS | {"target"}


class DirectoryEntry(TypedDict):
    path: str
    type: str


def _json_bytes(value: object) -> int:
    # ASCII escapes upper-bound UTF-8 JSON after the host decodes the plugin
    # text envelope. The reply budget leaves room for the host's wrapper.
    return len(json.dumps(value, ensure_ascii=True, separators=(",", ":")).encode("utf-8"))


def _bounded_integer(value: object, key: str, maximum: int) -> int:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ToolError(f"{key} must be an integer between 1 and {maximum}", kind="invalid_args")
    if not 1 <= value <= maximum or value != int(value):
        raise ToolError(f"{key} must be an integer between 1 and {maximum}", kind="invalid_args")
    return int(value)


def handle_ls(params: dict[str, Any]) -> dict[str, Any]:
    root, error = validate_dir(expand_and_resolve(params.get("path") or "."))
    if error:
        raise ToolError(error if _json_bytes(error) <= _MAX_BASE_BYTES else
                        "Directory is unavailable (path omitted)", kind="not_found")
    depth = _bounded_integer(params.get("max_depth", 1), "max_depth", 5)
    limit = _bounded_integer(params.get("limit", _DEFAULT_LIMIT), "limit", 1000)
    include_hidden = params.get("include_hidden", False)
    if not isinstance(include_hidden, bool):
        raise ToolError("include_hidden must be a boolean", kind="invalid_args")

    results: list[DirectoryEntry] = []
    scanned = 0
    reason: str | None = None
    unreadable = 0
    base = str(root)
    base_omitted = _json_bytes(base) > _MAX_BASE_BYTES

    def make_reply(stop: str | None, unreadable_count: int) -> dict[str, Any]:
        artifact = {
            "type": "ls_result",
            "base": "" if base_omitted else base,
            "base_omitted": base_omitted,
            "entries": results,
            "truncated": stop is not None,
            "truncation_reason": stop,
            "omitted_at_least": 1 if stop in ("entry_limit", "output_limit") else 0,
            "unscanned_at_least": 1 if stop == "scan_limit" else 0,
            "unreadable_directories": unreadable_count,
        }
        summary = f"ls: {len(results)} entries"
        if stop:
            summary += f" (truncated by {stop})"
        return envelope.ok(summary, artifacts=[artifact])

    def walk(directory: Path, remaining_depth: int) -> None:
        nonlocal scanned, reason, unreadable
        try:
            budget = _MAX_SCANNED - scanned
            with os.scandir(directory) as listing:
                entries = list(islice(listing, budget + 1))
            if len(entries) > budget:
                # Keep sorted results independent of OS enumeration order.
                reason = "scan_limit"
                return
            scanned += len(entries)
            for entry in sorted(entries, key=lambda item: item.name):
                if not include_hidden and entry.name.startswith("."):
                    continue
                is_directory = entry.is_dir(follow_symlinks=False)
                if is_directory and entry.name in _EXCLUDED:
                    continue
                if not is_directory and not entry.is_file(follow_symlinks=False):
                    continue
                if len(results) == limit:
                    reason = "entry_limit"
                    return
                path = Path(entry.path)
                results.append({"path": path.relative_to(root).as_posix(), "type": "dir" if is_directory else "file"})
                # Reserve enough space for truncation metadata and the maximum
                # possible unreadable count before admitting the next entry.
                if _json_bytes(make_reply("output_limit", _MAX_SCANNED)) > _MAX_REPLY_BYTES:
                    results.pop()
                    reason = "output_limit"
                    return
                if is_directory and remaining_depth > 1:
                    walk(path, remaining_depth - 1)
                    if reason is not None:
                        return
        except OSError as exc:
            if directory == root:
                message = f"Cannot list {directory}: {exc}"
                if _json_bytes(message) > _MAX_BASE_BYTES:
                    message = "Cannot read directory (path omitted)"
                raise ToolError(message, kind="unreadable") from exc
            unreadable += 1

    walk(root, depth)
    if reason is None and unreadable:
        reason = "unreadable"
    return make_reply(reason, unreadable)
