"""Bounded, read-only directory discovery for Codetools."""

from __future__ import annotations

import os
from itertools import islice
from pathlib import Path
from typing import Any, TypedDict

from .. import envelope
from ..errors import ToolError
from .paths import expand_and_resolve, validate_dir
from .walker import EXCLUDE_DIRS

_MAX_SCANNED = 10_000
_EXCLUDED = EXCLUDE_DIRS | {"target"}


class DirectoryEntry(TypedDict):
    path: str
    type: str


def _bounded_integer(value: object, key: str, maximum: int) -> int:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ToolError(f"{key} must be an integer between 1 and {maximum}", kind="invalid_args")
    if not 1 <= value <= maximum or value != int(value):
        raise ToolError(f"{key} must be an integer between 1 and {maximum}", kind="invalid_args")
    return int(value)


def handle_ls(params: dict[str, Any]) -> dict[str, Any]:
    root, error = validate_dir(expand_and_resolve(params.get("path") or "."))
    if error:
        raise ToolError(error, kind="not_found")
    depth = _bounded_integer(params.get("max_depth", 1), "max_depth", 5)
    limit = _bounded_integer(params.get("limit", 200), "limit", 1000)
    include_hidden = params.get("include_hidden", False)
    if not isinstance(include_hidden, bool):
        raise ToolError("include_hidden must be a boolean", kind="invalid_args")

    results: list[DirectoryEntry] = []
    scanned = 0
    reason: str | None = None
    unreadable = 0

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
                if is_directory and remaining_depth > 1:
                    walk(path, remaining_depth - 1)
                    if reason is not None:
                        return
        except OSError as exc:
            if directory == root:
                raise ToolError(f"Cannot list {directory}: {exc}", kind="unreadable") from exc
            unreadable += 1

    walk(root, depth)
    if reason is None and unreadable:
        reason = "unreadable"
    artifact = {
        "type": "ls_result",
        "base": str(root),
        "entries": results,
        "truncated": reason is not None,
        "truncation_reason": reason,
        "omitted_at_least": 1 if reason == "entry_limit" else 0,
        "unscanned_at_least": 1 if reason == "scan_limit" else 0,
        "unreadable_directories": unreadable,
    }
    summary = f"ls: {len(results)} entries under {root}"
    if reason:
        summary += f" (truncated by {reason})"
    return envelope.ok(summary, artifacts=[artifact])
