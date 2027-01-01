#!/usr/bin/env python3
"""Pack Council's release files with fixed metadata and no toolchain dependency."""
from __future__ import annotations

import argparse
import gzip
import hashlib
import io
import json
import sys
import tarfile
from collections.abc import Mapping
from pathlib import Path
from typing import Any


def archive_name(manifest: Mapping[str, Any], target: str) -> str:
    return f"council-{manifest['version']}-{target}.tar.gz"


def entrypoint_name(manifest: Mapping[str, Any], target: str) -> str:
    entrypoint = manifest["backend"]["entrypoint"].removeprefix("./")
    if target == "windows-x86_64" and not entrypoint.endswith(".exe"):
        return f"{entrypoint}.exe"
    return entrypoint


def release_paths(root: Path, manifest: Mapping[str, Any]) -> set[str]:
    paths = {"ui/panel.html", "docs/architecture.md", "README.md"}
    for panel in manifest["ui"]["panels"]:
        paths.add(panel["entry_scene"])
        paths.update(panel.get("scripts", []))
    for directory in ("schemas", "presets"):
        paths.update(path.relative_to(root).as_posix() for path in (root / directory).glob("*.json"))
    return paths


def package(root: Path, manifest: dict[str, Any], binary: Path, target: str, output: Path) -> Path:
    archive = output / archive_name(manifest, target)
    stage = archive.with_suffix("").with_suffix("")
    entrypoint = entrypoint_name(manifest, target)
    # All shipped interface files are UTF-8 text. Normalize checkout line
    # endings independently of the archive metadata on each runner.
    files = {name: (root / name).read_text(encoding="utf-8").encode("utf-8")
             for name in release_paths(root, manifest)}
    files[entrypoint] = binary.read_bytes()
    files["LICENSE.md"] = (root.parent / "LICENSE.md").read_text(encoding="utf-8").encode("utf-8")
    packed = {key: value for key, value in manifest.items() if key != "setup"}
    files["manifest.json"] = (json.dumps(packed, indent=2) + "\n").encode("utf-8")
    files["SHA256SUMS"] = "".join(
        f"{hashlib.sha256(data).hexdigest()}  {name}\n" for name, data in sorted(files.items())
    ).encode("utf-8")

    for name, data in files.items():
        path = stage / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        if name == entrypoint:
            path.chmod(0o755)

    # Use the declared inventory for the archive, even when the staging folder
    # already exists. Fix tar and gzip metadata independently of the runner.
    with (
        archive.open("wb") as stream,
        gzip.GzipFile(fileobj=stream, mode="wb", filename="", mtime=0) as compressed,
        tarfile.open(fileobj=compressed, mode="w") as tar,
    ):
        for name, data in sorted(files.items()):
            member = tarfile.TarInfo(name)
            member.size = len(data)
            member.mode = 0o755 if name == entrypoint else 0o644
            tar.addfile(member, io.BytesIO(data))
    return archive


def main() -> None:
    # The release workflow reads this filename with Bash on Windows too.
    sys.stdout.reconfigure(newline="\n")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--print-name", action="store_true")
    parser.add_argument("target")
    parser.add_argument("binary", type=Path, nargs="?")
    parser.add_argument("output", type=Path, nargs="?")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    manifest = json.loads((root / "manifest.json").read_text(encoding="utf-8"))
    if args.target not in manifest["release_targets"]:
        parser.error(f"{args.target!r} is not in manifest release_targets {manifest['release_targets']}")
    if args.print_name:
        print(archive_name(manifest, args.target))
    elif args.binary is None or args.output is None:
        parser.error("packing requires a built binary and an output directory")
    else:
        print(package(root, manifest, args.binary, args.target, args.output))


if __name__ == "__main__":
    main()
