"""Directory listings survive the tool-result window over worker stdio."""

import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from codetools_worker.framing import read_frame, write_frame


class DirectoryListingTest(unittest.TestCase):
    def test_bounded_listing_keeps_paths_and_metadata_intact(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary).resolve()
            short = root / "short"
            short.mkdir()
            for index in reversed(range(12)):
                (short / f"{index:02}.txt").touch()

            nested = root / "nested"
            nested.mkdir()
            paths = []
            quote = '"' if os.name != "nt" else ""
            for index in reversed(range(4)):
                directory = nested / f"{index:02}_{'folder_' * 5}"
                directory.mkdir()
                paths.append(directory.name)
                for leaf in reversed(range(12)):
                    file = directory / f"{leaf:02}_{'測' * 19}{quote}.txt"
                    file.touch()
                    paths.append(file.relative_to(nested).as_posix())

            deep = root / ("𠀀" * 48) / ("𠀁" * 48)
            deep.mkdir(parents=True)
            (deep / "one.txt").touch()
            replies = self._list_over_stdio([
                {"path": str(short), "limit": 1000},
                {"path": str(short)},
                {"path": str(short), "limit": 2},
                {"path": str(nested), "max_depth": 2, "limit": 1000},
                {"path": str(deep)},
            ])

        for reply in replies:
            # The host parses the plugin's text envelope, adds success, and
            # serializes this application dictionary for the model.
            projected = {"ok": True, "result": reply, "success": True}
            self.assertLess(len(json.dumps(projected, ensure_ascii=False).encode("utf-8")), 4000)
        complete, default, limited, clipped, deep_reply = [r["artifacts"][0] for r in replies]
        self.assertEqual(complete["base"], str(short))
        self.assertFalse(complete["truncated"])
        self.assertEqual(len(complete["entries"]), 12)
        self.assertEqual(len(default["entries"]), 10)
        self.assertEqual(default["truncation_reason"], "entry_limit")
        self.assertEqual(limited["entries"], complete["entries"][:2])
        self.assertEqual(limited["truncation_reason"], "entry_limit")
        self.assertTrue(clipped["truncated"])
        self.assertEqual(clipped["truncation_reason"], "output_limit")
        self.assertEqual(clipped["omitted_at_least"], 1)
        self.assertEqual(clipped["unscanned_at_least"], 0)
        self.assertEqual(clipped["unreadable_directories"], 0)
        self.assertGreater(len(clipped["entries"]), 2)
        self.assertEqual([e["path"] for e in clipped["entries"]], sorted(paths)[:len(clipped["entries"])])
        self.assertTrue(deep_reply["base_omitted"])
        self.assertEqual(deep_reply["base"], "")
        self.assertEqual(deep_reply["entries"], [{"path": "one.txt", "type": "file"}])

    @staticmethod
    def _list_over_stdio(calls: list[dict[str, str | int]]) -> list[dict]:
        requests = io.BytesIO()
        for request_id, args in enumerate(calls):
            request = {"id": str(request_id), "method": "ls", "params": args}
            write_frame(requests, json.dumps(request).encode("utf-8"))
        write_frame(requests, b'{"method":"shutdown"}')
        worker_path = Path(__file__).resolve().parents[1]
        proc = subprocess.run(
            [sys.executable, "-B", "-m", "codetools_worker"], cwd=worker_path,
            input=requests.getvalue(), capture_output=True, check=True, timeout=20,
        )
        responses = io.BytesIO(proc.stdout)
        assert json.loads(read_frame(responses))["method"] == "worker.ready"
        return [json.loads(read_frame(responses))["result"] for _ in calls]
