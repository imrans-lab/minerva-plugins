#!/usr/bin/env python3
"""Package a built Graphics executable and its panel for one release target."""

import argparse
import hashlib
import json
import shutil
import tarfile
import tempfile
from pathlib import Path

from packed_manifest import verify_packed_manifest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target")
    parser.add_argument("executable", type=Path)
    parser.add_argument("output_directory", type=Path)
    parser.add_argument("--qualification", action="store_true",
                        help="allow the unfinished description in a local check archive")
    args = parser.parse_args()

    source = Path(__file__).resolve().parent.parent / "graphics"
    manifest = json.loads((source / "manifest.json").read_text(encoding="utf-8"))
    if args.target not in manifest["release_targets"]:
        parser.error(f"undeclared Graphics target: {args.target}")
    if "<MINIMUM MINERVA BUILD>" in manifest["description"] and not args.qualification:
        parser.error("set the minimum Minerva build in graphics/manifest.json before release packing")

    name = f'{manifest["id"]}-{manifest["version"]}-{args.target}'
    output = args.output_directory
    if args.qualification:
        output /= "qualification"
    output.mkdir(parents=True, exist_ok=True)
    archive = output / f"{name}.tar.gz"
    backend = Path(manifest["backend"]["entrypoint"]).name
    if args.target.startswith("windows-"):
        backend += ".exe"

    packed = dict(manifest)
    packed.pop("setup", None)
    with tempfile.TemporaryDirectory(dir=output) as temporary:
        stage = Path(temporary) / "payload"
        stage.mkdir()
        packed_manifest = stage / "manifest.json"
        packed_manifest.write_text(json.dumps(packed, indent=2) + "\n", encoding="utf-8")
        verify_packed_manifest(manifest, json.loads(packed_manifest.read_text(encoding="utf-8")))
        shutil.copy2(args.executable, stage / backend)
        (stage / backend).chmod(0o755)
        shutil.copytree(source / "ui", stage / "ui")
        files = sorted(path for path in stage.rglob("*") if path.is_file())
        with (stage / "SHA256SUMS").open("w", encoding="utf-8", newline="\n") as sums:
            for path in files:
                with path.open("rb") as content:
                    digest = hashlib.file_digest(content, "sha256").hexdigest()
                sums.write(f"{digest}  {path.relative_to(stage).as_posix()}\n")

        temporary_archive = Path(temporary) / archive.name
        with tarfile.open(temporary_archive, "w:gz") as packed_archive:
            packed_archive.add(stage, arcname=".")
        temporary_archive.replace(archive)
    print(archive)


if __name__ == "__main__":
    main()
