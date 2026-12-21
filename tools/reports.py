"""Summarize public feedback without treating a local check as a final score."""

import json
import sys


def read_report(output):
    for name in ("*/*/runs/public/summary.json", "physical.json", "logic/summary.json",
                 "cells/simulation.json", "rtl/simulation.json"):
        for path in output.glob(name):
            try:
                report = json.loads(path.read_text())
                if not isinstance(report, dict):
                    raise ValueError("Expected a JSON object")
                return report
            except (OSError, ValueError) as error:
                print(f"Cannot read {path}: {error}", file=sys.stderr)
                return {}
    return {}


def summarize(stage, report, passed):
    summary = {key: report[key] for key in ("error", "metrics", "core_area", "area", "conditions",
                                                "cts_entry", "clock_quality")
               if key in report}
    for name in ("synthesis", "analysis"):
        section = report.get(name)
        if isinstance(section, dict) and "metrics" in section:
            summary[name] = section["metrics"]
    if passed and stage == "placement" and "score" in report:
        summary["area_ratio"] = report["score"]
    if stage in {"cts", "routing"}:
        clean = report.get("drc_clean")
        summary.update(hard_pass=passed, drc_clean=clean, strict_pass=passed and clean is True)
        if passed and "score" in report:
            summary["geometry_score"] = report["score"]
        if passed and clean is False:
            summary["credit"] = "partial" if stage == "routing" else "zero"
    if "drc" in report:
        summary["drc"] = report["drc"]
    return summary


def show(stage, output, returncode):
    report = read_report(output)
    summary = summarize(stage, report, returncode == 0)
    if summary:
        print("METRICS=" + json.dumps(summary))
    if (output / "base.log").exists():
        print(f"Base log: {output / 'base.log'}")
    if "credit" in summary:
        print("RESIDUAL_DRC=" + summary["credit"].upper())
    print("STATUS=" + ("FAIL" if returncode else "PASS"))
