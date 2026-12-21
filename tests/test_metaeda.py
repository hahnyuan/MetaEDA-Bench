"""Regression tests for the scoring rules and release bundle."""

import contextlib
import io
import math
import os
import sys
from types import SimpleNamespace
from pathlib import Path
import tempfile
import unittest

from tools import workspace
from tools.catalog import pages
from tools.docker import mounts
from score import DATA, catalog, points, quality, rows, score


class Scores(unittest.TestCase):
    def test_paper_table(self):
        expected = {
            "GPT-6.3 Astra": [127.0, 130.9, 201.1, 160.7, 66.6, 64.2, 131.7, 170.5],
            "DeepSeek-V4.1-Flash-1214": [56.1, 80.0, 117.1, 140.3, 44.9, 1.7, 43.5, 13.6],
            "MiniMax M4": [32.0, 53.7, 71.9, 81.9, 21.1, 0.0, 19.9, 0.0],
        }
        actual = score(rows(DATA / "trials.csv"))
        self.assertEqual(actual.keys(), expected.keys())
        for system, values in actual.items():
            self.assertEqual([round(x, 1) for x in values], expected[system])

    def test_reference_scale(self):
        trials = [dict(task, system="reference", status="pass") for task in catalog().values()]
        for value in score(trials)["reference"]:
            self.assertAlmostEqual(value, 100)
        self.assertAlmostEqual(points([0, 1]), 100 * (math.sqrt(2) - 1))

    def test_partial_route_uses_two_observations(self):
        task = catalog()["routing", "i2c-master"]
        trial = next(r for r in rows(DATA / "trials.csv")
                     if r["design"] == "i2c-master" and r["status"] == "partial")
        self.assertEqual((trial["route_drc"], trial["last_drc"]), ("504", "903"))
        self.assertAlmostEqual(quality(task, trial), (1967 / (1967 + 5040)) * (622 / (622 + 903)))
        self.assertEqual(quality(task, dict(status="failed")), 0)
        with self.assertRaises(ValueError):
            quality(catalog()["cts", "i2c-master"], trial)

    def test_incomplete_or_corrupt_panel(self):
        panel = list(rows(DATA / "trials.csv"))
        for invalid in (panel[1:], panel + panel[:1], [], [dict(panel[0], status="review"), *panel[1:]]):
            with self.assertRaises(ValueError):
                score(invalid)
        for bad in ("-1", "nan", "inf", "0", "1e-400", "1__2", "1e-307"):
            with self.subTest(area=bad), self.assertRaises(ValueError):
                score([dict(panel[0], area_um2=bad), *panel[1:]])

    def test_conflicting_evidence(self):
        task = catalog()["routing", "i2c-master"]
        trial = dict(status="pass", wire_um=12, vias=3)
        for bad in (dict(last_drc="4"), dict(last_drc="bad"), dict(hard_pass="False"), dict(hard_pass="")):
            with self.assertRaises((ValueError, ArithmeticError)):
                quality(task, dict(trial, **bad))

    def test_ambiguous_csv(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "bad.csv"
            for data in ("x,x\n1,2\n", "x,y\n1\n", "x,y\n1,2,3\n"):
                path.write_text(data)
                with self.assertRaises(ValueError):
                    list(rows(path))


class Bundle(unittest.TestCase):
    def test_wrong_pin_is_not_an_equivalent_layout(self):
        sys.path[:0] = [str(workspace.EVALUATOR / name) for name in ("eval", "public")]
        try:
            from correspondence import check_correspondence
        finally:
            del sys.path[:2]
        ports = SimpleNamespace(read_text=lambda: "module inv(input wire a,\noutput wire y);")
        netlist = ("module inv(input wire a, output wire y); wire n; "
                   "INVx1_ASAP7_75t_R/*pair*/u1 (.A(a), .Y(n)), u2 (.A(n), .Y(y)); endmodule")
        nets = {"a": {("PIN", "a"), ("u1", "A")}, "n": {("u1", "Y"), ("u2", "A")},
                "y": {("PIN", "y"), ("u2", "Y")}}
        sections = {"PINS": {"a": ["NET", "a", "DIRECTION", "INPUT"],
                             "y": ["NET", "y", "DIRECTION", "OUTPUT"]},
                    "NETS": {"a": ["ROUTED"], "n": ["COVER"], "y": ["ROUTED"]}}
        layout = SimpleNamespace(cells=dict.fromkeys(("u1", "u2"), "INVx1_ASAP7_75t_R"), section=sections.get,
                                 endpoints=lambda: nets)
        check_correspondence(layout, ports, netlist)
        nets["a"] = {("PIN", "a"), ("u1", "Y")}
        with self.assertRaisesRegex(ValueError, "endpoints"):
            check_correspondence(layout, ports, netlist)

    def test_readback_matches_all_base_clocks_and_loads(self):
        sys.path[:0] = [str(workspace.EVALUATOR / name) for name in ("eval", "public")]
        try:
            from readback import convert_timing, verify_timing
        finally:
            del sys.path[:2]
        for source in (workspace.TASKS / "end-to-end").glob("*/timing.sdc"):
            with self.subTest(source=source), tempfile.TemporaryDirectory() as tmp:
                out = Path(tmp)
                (out / "inputs").mkdir()
                timing = out / "inputs/timing.sdc"
                timing.write_bytes(source.read_bytes())
                period = convert_timing(out)
                text = timing.read_text()
                self.assertEqual(verify_timing(text, period), period)
                with_options = text.replace("set_load ", "set_load -pin_load ")
                self.assertEqual(verify_timing(with_options, period), period)
                with self.assertRaises(ValueError):
                    verify_timing(text.replace("set_load 1.0", "set_load 2.0"), period)

    def test_task_index_and_cards(self):
        for path, content in pages():
            self.assertEqual(path.read_text(), content, path)

    @unittest.skipUnless((workspace.SUITE / "lib-ss").is_dir(), "Run metaeda.py fetch first")
    def test_all_workspaces(self):
        for stage, design in catalog():
            with self.subTest(stage=stage, design=design), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                dest = root / "trial"
                with contextlib.redirect_stdout(io.StringIO()):
                    workspace.prepare(stage, design, dest)
                self.assertTrue((dest / "TASK.md").is_file())
                self.assertFalse(list(dest.rglob("reference.*")))
                self.assertFalse(list(dest.rglob("testbench.v")))
                self.assertEqual((dest / ".task").read_text().split(), [stage, design])
                views = list((dest / "env").iterdir())
                self.assertEqual({p.name for p in views},
                                 {"asap7", "asap7-cells", "asap7-lib", "asap7-lib-ss"})
                self.assertTrue(all(p.is_dir() for p in views))
                task = workspace.task_path(stage, design)
                if stage == "end-to-end":
                    for name in ("contract.md", "timing.sdc", "ports.v", "check.py"):
                        self.assertTrue((dest / name).is_file())
                    self.assertFalse((dest / "benchmark").exists())
                else:
                    self.assertTrue((dest / task / "timing.sdc").is_file())
                    ext = "v" if stage in ("rtl-coding", "synthesis") else "def"
                    self.assertTrue((dest / task / ("solution." + ext)).is_file())
                    self.assertTrue(os.access(dest / "check.sh", os.X_OK))
                    if stage == "placement":
                        self.assertTrue(os.access(dest / "floorplan.sh", os.X_OK))
                for source, _ in mounts(stage, design, root / "sandbox"):
                    self.assertTrue(source.exists(), source)


if __name__ == "__main__":
    unittest.main()
