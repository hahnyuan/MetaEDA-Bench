"""Test the public checker boundary without launching a licensed tool."""

import contextlib
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tools.check import candidates, validate_submission
from tools.fetch import fetch
from tools.reports import show, summarize


class Feedback(unittest.TestCase):
    def test_hard_pass_is_distinct_from_clean_geometry(self):
        report = {"drc_clean": False, "score": 0.6}
        for stage, credit in [("routing", "partial"), ("cts", "zero")]:
            with self.subTest(stage=stage), tempfile.TemporaryDirectory() as tmp:
                summary = Path(tmp) / stage / "example/runs/public/summary.json"
                summary.parent.mkdir(parents=True)
                summary.write_text(json.dumps(report))
                with contextlib.redirect_stdout(io.StringIO()) as text:
                    show(stage, Path(tmp), 0)
                metrics, warning, status = text.getvalue().splitlines()
                self.assertEqual(json.loads(metrics.removeprefix("METRICS=")), {
                    "hard_pass": True, "strict_pass": False, "drc_clean": False,
                    "geometry_score": 0.6, "credit": credit,
                })
                self.assertEqual(warning, "RESIDUAL_DRC=" + credit.upper())
                self.assertEqual(status, "STATUS=PASS")
        self.assertNotIn("credit", summarize("routing", report, False))
        clean = summarize("cts", {"drc_clean": True, "score": 1}, True)
        self.assertTrue(clean["strict_pass"])
        self.assertEqual(clean["geometry_score"], 1)

    def test_failed_timing_retains_measured_costs(self):
        metrics = {"area": 12, "worst_slack": -1}
        report = {"synthesis": {"metrics": metrics}}
        self.assertEqual(summarize("rtl-coding", report, False)["synthesis"], metrics)
        self.assertNotIn("area_ratio", summarize("placement", {"score": 0}, False))

    def test_truncated_report_does_not_hide_exit_status(self):
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "physical.json").write_text("{")
            with contextlib.redirect_stdout(io.StringIO()) as out, contextlib.redirect_stderr(io.StringIO()):
                show("end-to-end", Path(tmp), 7)
            self.assertIn("STATUS=FAIL", out.getvalue())


class Inputs(unittest.TestCase):
    def test_design_only_verilog(self):
        with tempfile.TemporaryDirectory() as tmp:
            source = Path(tmp) / "rtl.v"
            source.write_text("module t; /* initial */ wire initial_value; endmodule")
            validate_submission("i2c-master", source)
            for bad in ("initial/**/begin", "initial#1", "$finish;", "`include"):
                source.write_text(f"module t;{bad} endmodule")
                with self.assertRaises(ValueError):
                    validate_submission("i2c-master", source)

    def test_floorplan_output_must_stay_in_workspace(self):
        with tempfile.TemporaryDirectory() as tmp:
            for path in ("../other.def", "missing/floorplan.def", "."):
                with self.assertRaises(ValueError):
                    candidates("placement", "i2c-master", Path(tmp).resolve(), ["42", "42", path], True)

    def test_bad_download_does_not_leave_an_installation(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archive = root / "broken.tar.gz"
            archive.write_bytes(b"incomplete")
            with patch("tools.fetch.ROOT", root), patch("tools.fetch.SUITE", root / "tech"):
                with self.assertRaisesRegex(ValueError, "checksum"):
                    fetch(archive)
            self.assertEqual(list(root.iterdir()), [archive])
