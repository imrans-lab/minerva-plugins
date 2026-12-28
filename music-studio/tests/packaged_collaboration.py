"""Run the arranged-song collaboration case in an isolated packaged Minerva.

Start the packaged host with the Music Studio bundle installed, MCP enabled and
CEF debugging on port 9222. Supply the approved song JSON, the Minerva checkout
used for its packaged-test client, and a new .minsong path visible to the host.
Requires websocket-client for the editor interactions.
"""

import argparse
import importlib.util
import json
import sys
import time
from collections.abc import Callable
from contextlib import closing
from pathlib import Path
from typing import Any, TypeVar
from urllib.request import urlopen

import websocket

JSONResult = str | int | float | bool | list[Any] | dict[str, Any] | None
T = TypeVar("T")

def eventually(probe: Callable[[], T | None]) -> T:
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        result = probe()
        if result:
            return result
        time.sleep(0.1)
    raise AssertionError("The packaged editor did not reach the expected state")


def cdp(url: str, method: str, params: dict[str, Any]) -> JSONResult:
    with closing(websocket.create_connection(url, timeout=10)) as ws:
        ws.send(json.dumps({"id": 1, "method": method, "params": params}))
        while (reply := json.loads(ws.recv())).get("id") != 1:
            pass
    if "error" in reply or "exceptionDetails" in reply.get("result", {}):
        raise AssertionError(f"CEF operation failed: {method}")
    return reply.get("result", {}).get("result", {}).get("value")


def evaluate(url: str, expression: str) -> JSONResult:
    return cdp(url, "Runtime.evaluate", {
        "expression": expression, "returnByValue": True, "awaitPromise": True,
    })


def normalized_notes(rows: list[list[Any]]) -> list[tuple[Any, ...]]:
    return sorted((*row[:4], row[5] if len(row) > 5 else None) for row in rows)


def score_rows(song: dict[str, Any], part: dict[str, Any], drum: bool) -> list[str]:
    pitch_names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    meter = song["spb"]
    cells: list[list[str]] = [[] for _ in range(song["bars"] * meter)]
    for note in part["notes"]:
        start, pitch, length, velocity = note[:4]
        token = "x" if drum else f"{pitch_names[pitch % 12]}{pitch // 12 - 1}/{length}"
        string = note[5] if len(note) > 5 else None
        cells[start].append(f"{token}@{velocity}" + ("" if string is None else f"~{string + 1}"))
    return [" ".join(",".join(cell) or "-" for cell in cells[step:step + meter])
            for step in range(0, len(cells), meter)]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--minerva-source", required=True, type=Path)
    parser.add_argument("--score", required=True, type=Path)
    parser.add_argument("--document", required=True, type=Path)
    args = parser.parse_args()
    fixture = json.loads(args.score.read_text(encoding="utf-8"))
    assert (fixture["bars"], fixture["spb"], len(fixture["parts"])) == (76, 12, 12)
    document = args.document.resolve()
    with document.open("x", encoding="utf-8"):
        pass
    spec = importlib.util.spec_from_file_location(
        "packaged_host", args.minerva_source / "scripts/verify-packaged-sheets.py")
    assert spec is not None and spec.loader is not None
    host = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = host
    spec.loader.exec_module(host)
    client = host.MCPClient(host.MCP_PORT, time.monotonic() + 30)

    def call(name: str, **values: object) -> dict[str, Any]:
        client.deadline = time.monotonic() + 30
        reply = client.call(name, values, allow_error=True)
        assert not reply.get("error") and reply.get("ok") is not False and reply.get("success") is not False, name
        return reply

    def open_score() -> tuple[dict[str, Any], str]:
        call("minerva_open_file", path=str(document))
        panel = eventually(lambda: next((view for view in call("minerva_list_editors")["editors"]
                                         if view["name"] == document.name + " · Music Studio"), None))
        def find_page() -> str | None:
            with urlopen("http://127.0.0.1:9222/json/list", timeout=5) as response:
                targets = json.load(response)
            for target in targets:
                if target["type"] != "page" or not (url := target.get("webSocketDebuggerUrl")):
                    continue
                try:
                    if evaluate(url, "document.querySelector('#song-title')?.textContent") == document.name:
                        return url
                except (OSError, websocket.WebSocketException):
                    continue
            return None

        return panel, eventually(find_page)

    panel, url = open_score()

    def studio(name: str, **values: object) -> dict[str, Any]:
        return call("minerva_music_studio_" + name, view_id=panel["view_id"], **values)

    def contents() -> dict[str, Any]:
        return json.loads(evaluate(url, "window.minerva.document.snapshot().then(snapshot => snapshot.text)"))

    instruments = {item["id"]: item for item in studio("instruments")["instruments"]}
    changes: list[dict[str, Any]] = [{
        "action": "create_song", "bars": fixture["bars"], "meter": "3/4",
        "tempo": fixture["bpm"], "fifths": fixture["fifths"],
        "title": "Shchedryk (Mykola Leontovych, 1916), rock arrangement", "credit": fixture["credit"],
    }]
    for part in fixture["parts"]:
        changes.append({"action": "add_instrument", "instrument": part["inst"], "name": part["name"]})
        changes.append({"action": "write_bars", "part": part["name"], "from_bar": 1,
                        "to_bar": fixture["bars"], "rows": score_rows(fixture, part, instruments[part["inst"]]["drum"])})
    studio("edit", revision=studio("context")["revision"], changes=changes)
    before = contents()
    assert before["bars"] == fixture["bars"] and before["spb"] == fixture["spb"]
    assert (before["title"], before["credit"]) == (changes[0]["title"], fixture["credit"])
    for expected, actual in zip(fixture["parts"], before["parts"], strict=True):
        assert (actual["name"], actual["inst"]) == (expected["name"], expected["inst"])
        assert normalized_notes(expected["notes"]) == normalized_notes(actual["notes"]), expected["name"]
    assert evaluate(url, "parts().length === 12 && staves().flatMap(staff => staff.ix).length === 12")
    artwork = evaluate(url, """(() => {
      const box = document.querySelector('#score').getBoundingClientRect();
      return {whole: document.querySelector('#zm').value === '0',
        labels: [...document.querySelectorAll('#score svg text')].filter(item => {
          const label = item.getBoundingClientRect();
          return label.top >= box.top && label.bottom <= box.bottom;
        }).map(item => item.textContent)};
    })()""")
    labels = {"Drums", *(part["name"] for part in before["parts"] if not instruments[part["inst"]]["drum"])}
    assert artwork["whole"] and labels.issubset(artwork["labels"]), "Some staves fall outside Whole band view"

    x, y, width = evaluate(url, "(() => {const r=document.querySelector('#tl').getBoundingClientRect();return [r.x,r.y,r.width]})()")
    for event, portion in [("mousePressed", 0.30), ("mouseMoved", 0.41), ("mouseReleased", 0.41)]:
        cdp(url, "Input.dispatchMouseEvent", {
            "type": event, "x": x + portion * width, "y": y + 16, "button": "left",
            "buttons": 0 if event == "mouseReleased" else 1, "clickCount": 1,
        })
    state = studio("context")
    first, last = state["here"]
    assert state["loop"] == [first, last] == [int(ratio * fixture["bars"]) + 1 for ratio in (0.30, 0.41)]
    name = fixture["parts"][0]["name"]
    studio("edit", revision=state["revision"], changes=[{"action": "fade", "part": name, "direction": "out"}])
    after = contents()
    assert before != after
    def outside(row: list[Any]) -> bool:
        return not first <= row[0] // fixture["spb"] + 1 <= last

    for old, new in zip(before["parts"], after["parts"], strict=True):
        if old["name"] != name:
            assert old == new
            continue
        assert [row for row in old["notes"] if outside(row)] == [row for row in new["notes"] if outside(row)]
        assert [row for row in old["notes"] if not outside(row)] != [row for row in new["notes"] if not outside(row)]
    evaluate(url, "document.querySelector('#undo').click()")
    eventually(lambda: contents() == before)
    evaluate(url, "document.querySelector('#redo').click()")
    eventually(lambda: contents() == after)
    call("minerva_doc_save", view_id=panel["view_id"])
    assert json.loads(document.read_text(encoding="utf-8")) == after
    for _ in range(2):
        views = [view for view in call("minerva_list_editors")["editors"]
                 if view.get("document_id") == panel["document_id"]]
        if not views:
            break
        call("minerva_close_editor", editor_name=views[-1]["name"], force=True)
    panel, url = open_score()
    assert contents() == after
    print("PASS packaged 76-bar collaboration, exact notes, loop, Undo, Redo, and save/reopen")


if __name__ == "__main__":
    main()
