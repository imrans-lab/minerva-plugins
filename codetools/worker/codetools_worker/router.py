"""Tool router for the Code Tools worker (DCR 019e7b6609, P1.2).

Maps a method name to its handler and GUARANTEES every routed call returns a
validated unified envelope (see envelope.py):

  - handler returns an envelope            -> validated and returned as-is
  - handler raises ToolError               -> converted to an error envelope
                                              (status='error'); the call succeeds
  - method is unknown                      -> MethodError (transport ok=false)

Later phases register their subsystem handlers in ROUTES (files /
code-visualizer / code-probe). They add entries here and return envelopes via
the envelope helpers — they do NOT invent their own result shape. This is the
single dispatch + result contract the whole plugin shares.
"""

from __future__ import annotations

from . import code_visualizer, envelope, methods, paging, sightline_probe
from .errors import MethodError, ToolError
from .files.glob_handler import handle_glob
from .files.grep_handler import handle_grep
from .files.bash_handler import handle_bash
from .files.cwd_handler import handle_cwd
from .files.ls_handler import handle_ls

# method name -> handler(params: dict) -> envelope dict
ROUTES = {
    "ping": methods.ping,
    # P1.3 — code-visualizer (vendored code-magic @9cc9403). 9 tools, each
    # returns a typed-artifact envelope. See worker/codetools_worker/code_visualizer.py.
    "query": code_visualizer.query,
    "get_context": code_visualizer.get_context,
    "stale_check": code_visualizer.stale_check,
    "get_diff": code_visualizer.get_diff,
    "analyze": code_visualizer.analyze,
    "set_description": code_visualizer.set_description,
    "describe_symbol": code_visualizer.describe_symbol,
    "set_tags": code_visualizer.set_tags,
    "undescribed": code_visualizer.undescribed,
    # P1.4 — full code graph with precomputed layout positions.
    "get_graph": code_visualizer.get_graph,
    # P2.1 — file-primitive tools (glob, grep, bash, cwd).
    "glob": handle_glob,
    "grep": handle_grep,
    "bash": handle_bash,
    "cwd": handle_cwd,
    "ls": handle_ls,
    # P3.2 — sightline (code-probe) tools: explore, inspect, validate.
    "explore": sightline_probe.explore,
    "inspect": sightline_probe.inspect,
    "validate": sightline_probe.validate,
}


def route(method, params):
    """Dispatch `method` and return a validated unified envelope.

    Raises MethodError for an unknown method (a protocol fault, surfaced by the
    dispatcher as ok=false). Handler ToolError becomes an error envelope.

    A caller bounded by the host's control-lane cap (an HTML panel) may pass a
    `page` argument; paging.route then delivers the envelope in parts. See
    paging.py — handlers are unaware of it and unpaged callers see no change.
    """
    handler = ROUTES.get(method)
    if handler is None:
        raise MethodError("internal", "unknown method: %s" % method)
    try:
        env = paging.route(method, params or {}, handler)
    except ToolError as exc:
        return envelope.error(str(exc), kind=exc.kind)
    return envelope.validate(env)
