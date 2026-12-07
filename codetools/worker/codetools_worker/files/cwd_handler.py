"""Resolve and validate a directory for the plugin's chat-local cwd store."""

from __future__ import annotations

from pathlib import Path
from typing import Any

from .. import envelope
from ..errors import ToolError
from .paths import expand_and_resolve, validate_dir


def handle_cwd(params: dict[str, Any]) -> dict[str, Any]:
    """Return the effective directory or validate a requested replacement."""
    base = params.get("base_directory") or str(Path.cwd())
    raw_path = params.get("path")
    action = "get"
    source = params.get("base_source", "worker")
    current = Path(base)
    if raw_path is not None:
        current, error = validate_dir(expand_and_resolve(str(raw_path), base))
        if error:
            raise ToolError(error, kind="not_found")
        action = "set"
        source = "chat_cwd"
    return envelope.ok(
        f"cwd: {current} ({source})",
        artifacts=[{
            "type": "cwd_result",
            "action": action,
            "directory": str(current),
            "source": source,
        }],
    )
