"""Run inside a licensed evaluator image. Only public test vectors are mounted."""

import json
import subprocess
import sys
from pathlib import Path

WORK = Path("/work")
DATA = WORK / "data"
PDK = WORK / "env/asap7.json"
IN = Path("/in")
sys.path.insert(0, str(WORK / "eval"))

from common import EvaluationError, digest, load_config, write_json
from genus.analyze import run_analysis
from innovus import stages
from netlist.structure import check_structure, library_cells, library_symbols
from pdk_config import load_pdk
from readback import readback
from questasim.hdl import simulate_hdl


def standalone(stage, task):
    """Run the base checks before testing the selected timing level."""
    name = task.name
    script = WORK / "eval" / ("eval_" + stage.replace("-", "_") + ".py")
    ext = "v" if stage in ("rtl-coding", "synthesis") else "def"
    cmd = [sys.executable, script, "--task", name, "--candidate", IN / f"candidate.{ext}"]
    if stage == "rtl-coding":
        cmd += ["--top", name.replace("-", "_"), "--sdc", task / "timing.sdc",
                "--testbench", task / "testbench.v"]
    cmd += ["--output", DATA / stage / name / "runs/public"]
    with (DATA / "base.log").open("w") as log:
        subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, check=True)
    summary = DATA / stage / name / "runs/public/summary.json"
    base = json.loads(summary.read_text())
    try:
        if base.get("candidate_sha256") != digest(IN / f"candidate.{ext}"):
            raise ValueError("Candidate changed between checks")
        subprocess.run([sys.executable, "/supp/gate.py"], check=True)
    except (ValueError, subprocess.CalledProcessError):
        # A timing failure has its own report. A broken check must not leave a stale pass.
        if json.loads(summary.read_text()).get("status") == "pass":
            base.update(status="error", error="Additional check did not complete", score=0)
            write_json(summary, base)
        raise
    report = json.loads(summary.read_text())
    # The public service accepts hard-gate passes and reports residual DRC separately.
    return report["status"] == "pass" and report["conditions"]["pass"]


def floorplan(task, width, height):
    out = DATA / "floorplan"
    out.mkdir()
    stages.prepare(out, netlist=task / "design.v", sdc=task / "timing.sdc",
                   top=task.name.replace("-", "_"), core=(width, height), mode="floorplan")
    stages.stage(out, "syn")
    stages.stage(out, "place")
    return (out / "place/input.def").is_file()


def end_to_end(task, mode):
    top = task.name.replace("-", "_")
    views = load_pdk(PDK)

    def simulate(name, source, gates):
        simulate_hdl([source, task / "testbench.v"], DATA / name,
                     load_config(resolve_pdk=False), top="testbench",
                     libraries=views["verilog"] if gates else [], standard_cells=gates)

    if mode in ("rtl", "physical"):
        simulate("rtl", IN / "rtl.v", False)
    if mode == "rtl":
        return True
    cells = IN / "cells.v"
    structure = check_structure(cells.read_text(), library_cells(views["libraries"]), top,
                                reserved_names=library_symbols(views["verilog"]))
    if structure["modules"] != [top]:
        raise ValueError("End-to-end submissions must use a flat netlist")
    simulate("cells", cells, True)
    if mode == "cells":
        report = run_analysis(cells, PDK, task / "timing.sdc", DATA / "logic", top=top)
        return report["metrics"]["worst_slack"] >= 0
    simulate("readback", readback(task, top, IN, DATA), True)
    return True


def main(stage, name, *args):
    task = WORK / "benchmark" / stage / name
    if stage == "end-to-end":
        return end_to_end(task, *args)
    if args:
        return floorplan(task, *args)
    return standalone(stage, task)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run the checker with Python assertions enabled")
    try:
        passed = main(*sys.argv[1:])
    except (OSError, ValueError, EvaluationError, subprocess.CalledProcessError, RuntimeError) as error:
        print(error, file=sys.stderr)
        passed = False
    print("PUBLIC CHECK:", "PASS" if passed else "FAIL")
    sys.exit(0 if passed else 1)
