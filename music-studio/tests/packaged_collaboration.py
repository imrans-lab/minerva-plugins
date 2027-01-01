"""Run the arranged-song collaboration, playback and version cases.

Run with a private Linux X11 packaged app at 1440x900 with Music Studio,
MCP and CEF debugging on port 9222. Supply the matching Minerva checkout
and a new .minsong path. Requires websocket-client, libX11 and libXtst.
Pass --undo-at and --redo-at for a different toolbar layout.
On success, close the app through the window manager while the final playback runs.
"""

import argparse
import ctypes as ct
import importlib.util
import json
import sys
import time
from collections.abc import Callable
from contextlib import closing
from copy import deepcopy
from pathlib import Path
from typing import Any, TypeVar
from urllib.request import urlopen

import websocket

JSONResult = str | int | float | bool | list[Any] | dict[str, Any] | None
T = TypeVar("T")

def eventually(probe: Callable[[], T | None], timeout: float = 30) -> T:
    deadline = time.monotonic() + timeout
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


def click_page(url: str, selector: str) -> None:
    rectangle = evaluate(url, f"""(() => {{
      const button = document.querySelector({json.dumps(selector)});
      const bounds = button.getBoundingClientRect();
      return {{ x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2 }};
    }})()""")
    for event, buttons in [("mousePressed", 1), ("mouseReleased", 0)]:
        cdp(url, "Input.dispatchMouseEvent", {
            "type": event, **rectangle, "button": "left", "buttons": buttons, "clickCount": 1,
        })


class WindowAttributes(ct.Structure):
    _fields_ = [
        ("position_and_size", ct.c_int * 6), ("visual", ct.c_void_p), ("root", ct.c_ulong),
        ("class_and_gravity", ct.c_int * 4), ("backing_planes", ct.c_ulong), ("backing_pixel", ct.c_ulong),
        ("save_under", ct.c_int), ("colormap", ct.c_ulong), ("map_installed", ct.c_int),
        ("map_state", ct.c_int), ("event_masks", ct.c_long * 3), ("override_redirect", ct.c_int),
        ("screen", ct.c_void_p),
    ]


def click_toolbar(x: int, y: int) -> None:
    xlib, xtest = ct.CDLL("libX11.so.6"), ct.CDLL("libXtst.so.6")
    pointer, window = ct.c_void_p, ct.c_ulong
    xlib.XOpenDisplay.restype = pointer
    xlib.XDefaultRootWindow.argtypes, xlib.XDefaultRootWindow.restype = [pointer], window
    xlib.XQueryTree.argtypes = [
        pointer, window, ct.POINTER(window), ct.POINTER(window), ct.POINTER(ct.POINTER(window)), ct.POINTER(ct.c_uint),
    ]
    xlib.XFetchName.argtypes = [pointer, window, ct.POINTER(pointer)]
    xlib.XGetWindowAttributes.argtypes = [pointer, window, ct.POINTER(WindowAttributes)]
    xlib.XFree.argtypes = [pointer]
    xlib.XRaiseWindow.argtypes = [pointer, window]
    xlib.XSetInputFocus.argtypes = [pointer, window, ct.c_int, window]
    xlib.XCloseDisplay.argtypes = [pointer]
    xtest.XTestFakeMotionEvent.argtypes = [pointer, ct.c_int, ct.c_int, ct.c_int, window]
    xtest.XTestFakeButtonEvent.argtypes = [pointer, ct.c_uint, ct.c_int, window]
    display = xlib.XOpenDisplay(None)
    assert display, "The packaged test needs a private X11 display"

    def children_of(owner: int) -> list[int]:
        children, count = ct.POINTER(window)(), ct.c_uint()
        root, parent = window(), window()
        try:
            assert xlib.XQueryTree(display, owner, ct.byref(root), ct.byref(parent),
                                  ct.byref(children), ct.byref(count))
            return [children[index] for index in range(count.value)]
        finally:
            if children:
                xlib.XFree(ct.cast(children, pointer))

    try:
        windows = children_of(xlib.XDefaultRootWindow(display))
        while windows:
            view = windows.pop()
            attributes = WindowAttributes()
            if not xlib.XGetWindowAttributes(display, view, ct.byref(attributes)) or attributes.map_state != 2:
                continue
            title = pointer()
            if xlib.XFetchName(display, view, ct.byref(title)) and title:
                name = ct.string_at(title)
                xlib.XFree(title)
                if b"Minerva" in name:
                    xlib.XRaiseWindow(display, view)
                    xlib.XSetInputFocus(display, view, 2, 0)
                    assert xtest.XTestFakeMotionEvent(display, -1, x, y, 0)
                    assert xtest.XTestFakeButtonEvent(display, 1, 1, 0)
                    assert xtest.XTestFakeButtonEvent(display, 1, 0, 70)
                    break
            windows.extend(children_of(view))
        else:
            raise AssertionError("Could not find the native Minerva window")
    finally:
        xlib.XCloseDisplay(display)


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


def wait_for_playback(studio: Callable[..., dict[str, Any]]) -> None:
    eventually(lambda: studio("context")["playback_state"] == "playing", timeout=150)


def check_mixing_scene(studio: Callable[..., dict[str, Any]],
                       contents: Callable[[], dict[str, Any]], url: str) -> None:
    guitars = {"Lead guitar", "Rhythm guitar"}
    original = contents()
    original_parts = {part["name"]: part for part in original["parts"]}
    assert not evaluate(url, "navigator.userActivation.hasBeenActive")
    denied = studio("playback", action="play", allow_failure=True)
    assert denied["ok"] is False and "clicks once in Music Studio" in denied["message"], denied
    assert evaluate(url, "document.querySelector('#play').textContent") == "Play"

    click_page(url, "#song-title")
    revision = studio("context")["revision"]
    moved = studio("playback", action="go_to_bar", bar=17)
    assert (moved["playhead"], moved["revision"]) == (17, revision)
    looped = studio("playback", action="set_loop", from_bar=21, to_bar=22)
    assert (looped["loop"], looped["revision"]) == ([21, 22], revision)
    muted = studio("playback", action="mute", parts=sorted(guitars), enabled=True)
    assert {part["name"] for part in muted["muted"]} == guitars
    muted_song = deepcopy(original)
    for part in muted_song["parts"]:
        if part["name"] in guitars:
            part["mute"] = True
    assert contents() == muted_song

    evaluate(url, """(() => {
      const schedule = fire;
      const observation = window.__musicStudioTestPlayback = { bars: [], schedule };
      fire = (rig, step, time) => {
        const scheduledBar = Math.floor(step / BS()) + 1;
        if (observation.bars.length < 3 && observation.bars.at(-1) !== scheduledBar) {
          observation.bars.push(scheduledBar);
        }
        return schedule(rig, step, time);
      };
    })()""")
    started = studio("playback", action="play")
    assert (started["state"], started["revision"]) in (("starting", muted["revision"]), ("playing", muted["revision"]))
    wait_for_playback(studio)
    transitions = eventually(lambda: evaluate(url, """(() => {
      const observation = window.__musicStudioTestPlayback;
      return observation.bars.length === 3 ? observation.bars : null;
    })()"""))
    assert transitions == [21, 22, 21], transitions
    playhead = "Math.floor(at / BS()) + 1"
    eventually(lambda: evaluate(url, playhead) == 22)
    eventually(lambda: evaluate(url, playhead) == 21)
    guitar_ids = json.dumps([original_parts[name]["id"] for name in sorted(guitars)])
    eventually(lambda: evaluate(url, f"playing && {guitar_ids}.every(id => (rig.p[id]?.v.gain.value ?? 0) < 0.001)"))
    evaluate(url, """(() => {
      const observation = window.__musicStudioTestPlayback;
      fire = observation.schedule;
      observation.player = playingAttempt;
      observation.rig = rig;
    })()""")

    violin = original_parts["Violins"]
    violin_id = json.dumps(violin["id"])
    gain = f"rig.p[{violin_id}].v.gain.value"
    previous_gain = evaluate(url, gain)
    volume = min(100, violin["k"]["vol"] + 15)
    raised = studio("edit", revision=muted["revision"], changes=[{
        "action": "set_sound", "part": "Violins", "control": "vol", "value": volume,
    }])
    eventually(lambda: evaluate(url, f"""playing && playingAttempt === window.__musicStudioTestPlayback.player &&
      rig === window.__musicStudioTestPlayback.rig && {gain} > {previous_gain} + 0.01"""))
    evaluate(url, "delete window.__musicStudioTestPlayback")
    stopped = studio("playback", action="stop")
    assert (stopped["state"], stopped["revision"]) == ("stopped", raised["revision"])
    raised_song = deepcopy(muted_song)
    next(part for part in raised_song["parts"] if part["name"] == "Violins")["k"]["vol"] = volume
    assert contents() == raised_song

    request = studio("check")
    expected = {(name, "muted") for name in guitars}
    assert {(part["part"], part["reason"]) for part in request["excluded_parts"]} == expected

    def completed_check() -> dict[str, Any] | None:
        status = studio("check", job=request["job"])
        assert status["status"] != "failed", status
        return status if status["status"] == "done" else None

    finished = eventually(completed_check, timeout=150)
    assert {(part["part"], part["reason"]) for part in finished["excluded_parts"]} == expected
    click_page(url, "#undo")
    eventually(lambda: contents() == muted_song)
    click_page(url, "#undo")
    eventually(lambda: contents() == original)
    studio("playback", action="play")
    wait_for_playback(studio)
    eventually(lambda: evaluate(url, f"playing && {guitar_ids}.every(id => rig.p[id].v.gain.value > 0)"))
    studio("playback", action="stop")
    print("PASS Music Studio playback, mix controls, and Undo")


def check_kept_versions(studio: Callable[..., dict[str, Any]],
                        contents: Callable[[], dict[str, Any]], url: str) -> None:
    violin_id = next(part["id"] for part in contents()["parts"] if part["name"] == "Violins")

    def edit(*changes: dict[str, Any], allow_failure: bool = False) -> dict[str, Any]:
        return studio("edit", revision=studio("context")["revision"], changes=list(changes),
                      allow_failure=allow_failure)

    def arrangement() -> tuple[list[dict[str, Any]], int]:
        current = contents()
        return current["parts"], current["bars"]

    before_keep = [arrangement()]
    click_page(url, "#keep")
    eventually(lambda: len(contents()["versions"]) == 1)
    assert contents()["versions"][0]["label"].startswith("Yours, ")
    for number in range(1, 5):
        changes = [{"action": "rename_instrument", "part": violin_id, "name": f"Violins {number}"}]
        if number == 4:
            changes.append({"action": "add_bars", "bars": 1})
        edit(*changes)
        before_keep.append(arrangement())
        edit({"action": "keep_version"})

    edit({"action": "rename_instrument", "part": violin_id, "name": "Violins final"})
    full = contents()
    versions = full["versions"]
    assert len(versions) == len({json.dumps([v["bars"], v["parts"]], sort_keys=True) for v in versions}) == 5
    oldest = versions[0]["label"]
    declined = edit({"action": "keep_version"}, allow_failure=True)
    assert declined["ok"] is False and oldest in declined["message"], declined
    assert contents() == full

    replaced = edit({"action": "keep_version", "replace_oldest": True})
    assert replaced["changes"][0]["dropped_version"] == oldest
    kept = contents()
    assert kept["versions"][:-1] == versions[1:]
    assert kept["versions"][-1]["parts"] == full["parts"] and kept["versions"][-1]["bars"] == full["bars"]
    eventually(lambda: oldest in evaluate(url, "document.querySelector('#st').textContent"))

    middle = len(kept["versions"]) // 2
    version = studio("context")["versions"][middle]
    # Replacing the oldest moved every surviving snapshot one slot earlier.
    expected = before_keep[middle + 1]
    edit({"action": "restore_version", "version": version["number"]})
    assert arrangement() == expected
    click_page(url, "#undo")
    eventually(lambda: contents() == kept)
    print("PASS Music Studio kept versions, replacement, restore, and Undo")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--minerva-source", required=True, type=Path)
    parser.add_argument("--score", type=Path, default=Path(__file__).with_name("carol_for_test.json"))
    parser.add_argument("--undo-at", nargs=2, type=int, default=(832, 68))
    parser.add_argument("--redo-at", nargs=2, type=int, default=(874, 68))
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

    def call(name: str, *, allow_failure: bool = False, **values: object) -> dict[str, Any]:
        client.deadline = time.monotonic() + 30
        reply = client.call(name, values, allow_error=True)
        if not allow_failure:
            assert not reply.get("error") and reply.get("ok") is not False and reply.get("success") is not False, (name, reply)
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
    click_toolbar(*args.undo_at)
    eventually(lambda: contents() == before)
    click_toolbar(*args.redo_at)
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
    check_mixing_scene(studio, contents, url)
    check_kept_versions(studio, contents, url)
    call("minerva_doc_save", view_id=panel["view_id"])
    studio("playback", action="play")
    wait_for_playback(studio)


if __name__ == "__main__":
    main()
