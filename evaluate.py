"""Run inside a licensed evaluator image. Only public test vectors are mounted."""

import json
from collections import defaultdict
import re
import shutil
import subprocess
import sys
from pathlib import Path

WORK = Path("/work")
DATA = WORK / "data"
PDK = WORK / "env/asap7.json"
IN = Path("/in")
sys.path.insert(0, str(WORK / "eval"))

from common import EvaluationError, digest, load_config
from genus.analyze import run_analysis
from innovus import stages
from netlist.structure import Parser, check_structure, library_cells, library_symbols
from pdk_config import load_pdk
from physical.def_file import Def, routing_layers
from physical.metrics import read_metrics
from physical.native import import_diagnostics
from physical.scoring import drc_report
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
    subprocess.run([sys.executable, "/supp/gate.py"], check=True)
    report = json.loads((DATA / stage / name / "runs/public/summary.json").read_text())
    if report["status"] != "pass" or not report["conditions"]["pass"]:
        return False
    return stage not in ("routing", "cts") or report["drc_clean"] is True


def floorplan(task, width, height):
    out = DATA / "floorplan"
    out.mkdir()
    stages.prepare(out, netlist=task / "design.v", sdc=task / "timing.sdc",
                   top=task.name.replace("-", "_"), core=(width, height), mode="floorplan")
    stages.stage(out, "syn")
    stages.stage(out, "place")
    return (out / "place/input.def").is_file()


class FlatNetlist(Parser):
    """Collect named pin connections while parsing the submitted cell netlist."""

    def __init__(self, source):
        super().__init__(source)
        if "assign" in self.items:
            raise ValueError("Use direct pin connections instead of aliases in the flat netlist")
        self.instances = {}
        self.nets = defaultdict(set)

    def instance(self):
        master = self.identifier()
        names = []
        while True:
            name = self.identifier()
            names.append(name)
            self.instances[name] = master
            self.take("(")
            while self.peek() != ")":
                self.take(".")
                pin = self.identifier()
                self.take("(")
                if self.peek() != ")":
                    start = self.i
                    self.connection()
                    net = "".join(self.items[start:self.i])
                    self.nets[net].add((name, pin))
                self.take(")")
                if self.peek() != ")":
                    self.take(",")
            self.take(")")
            if self.peek() != ",":
                break
            self.take(",")
        self.take(";")
        return master, names


def check_correspondence(layout, ports_file, source):
    """Compare signal endpoints before import can discard invalid geometry."""
    parsed = FlatNetlist(source)
    parsed.parse()
    nets = parsed.nets
    placed = {k: v for k, v in layout.cells.items() if not v.startswith("FILLER")}
    if not placed or placed != parsed.instances:
        raise ValueError("Instance names or masters differ between cells.v and top.def")

    ports = {}
    for direction, msb, group in re.findall(
        r"(input|output)\s+wire\s*(?:\[\s*(\d+):0\]\s*)?([\w ,]+)", ports_file.read_text()
    ):
        for name in filter(None, map(str.strip, group.split(","))):
            names = [name] if not msb else [f"{name}[{bit}]" for bit in range(int(msb) + 1)]
            for bit in names:
                ports[bit] = direction.upper()
                nets[bit].add(("PIN", bit))
    pins = layout.section("PINS")
    # Some accepted layouts express supplies only in SPECIALNETS.
    if set(pins) - {"VDD", "VSS"} != set(ports):
        raise ValueError("DEF signal ports differ from the specification")
    for name, direction in ports.items():
        pin = pins[name]
        if pin[pin.index("NET") + 1] != name or pin[pin.index("DIRECTION") + 1] != direction:
            raise ValueError(f"Incorrect connection or direction for pin {name}")
    if layout.endpoints() != nets:
        raise ValueError("Signal endpoints differ between cells.v and top.def")
    for name, record in layout.section("NETS").items():
        if len(nets[name]) > 1 and not {"ROUTED", "FIXED", "COVER"}.intersection(record):
            raise ValueError(f"Unrouted net: {name}")


def readback(task, top):
    """Import the submitted DEF, never place, route or repair it."""
    layout = Def.read(IN / "top.def")
    # Cache an absent VIAS section too, to avoid scanning the DEF for every token.
    layout._sections["VIAS"] = layout.section("VIAS")
    routing_layers(layout)
    if layout.design != top or layout.units != 4000:
        raise ValueError("Expected the specified top and 4,000 database units per micrometre")
    check_correspondence(layout, task / "ports.v", (IN / "cells.v").read_text())
    out = DATA / "pnr"
    out.mkdir()
    stages.prepare(out, netlist=IN / "cells.v", sdc=task / "timing.sdc", top=top,
                   mode="analysis", candidate=IN / "top.def", constraints=out / "scripts/mmmc.tcl")
    # The readback flow uses picoseconds. The supplied I/O delays are zero.
    timing = out / "inputs/timing.sdc"
    original = timing.read_text()
    period = re.search(r"-period ([0-9.]+) ", original)[1]
    if (original.count("-period ") != 1 or original.count("transition 0.01 ") != 2
            or any(" 0.0 " not in line for line in original.splitlines() if "_delay " in line)):
        raise ValueError("Unexpected base SDC format")
    ps = float(period) * 1000
    converted = original.replace("set_units -time ns", "set_units -time ps")
    converted = converted.replace("-period " + period + " ", f"-period {ps} ")
    timing.write_text(converted.replace("transition 0.01 ", "transition 10.0 "))
    (out / "extract").mkdir()
    shutil.copyfile(IN / "cells.v", out / "extract/design.v")

    script = out / "scripts/analyze.tcl"
    script.write_text(script.read_text().replace(
        "source $scripts/connectivity.tcl",
        "verifyConnectivity -type all -error 1000000 -warning 1000000 "
        "-report $out/$stage/connectivity_all.rpt\n"
        "verifyConnectivity -type all -noAntenna -error 1000000 -warning 1000000 "
        "-report $out/$stage/connectivity.rpt"
    ).replace(
        "    puts $metrics",
        "    report_timing $mode -view $view -max_paths 10 > $out/$stage/${check}_paths.rpt\n"
        "    puts $metrics"
    ))
    manifest = out / "manifest.json"
    info = json.loads(manifest.read_text())
    info["scripts"]["analyze.tcl"] = digest(script)
    info["inputs"]["timing.sdc"] = digest(timing)
    manifest.write_text(json.dumps(info, indent=2))
    stages.stage(out, "analyze")
    result = out / "analyze"
    actual = (result / "analyze.sdc").read_text()
    measured = float(re.search(r"create_clock .*?-period ([0-9.]+)", actual)[1])
    if not abs(measured - ps) < 0.0011:
        raise ValueError("Readback changed the clock period")
    if not re.search(r"set_input_transition 10(?:\.0+)? ", actual):
        raise ValueError("Unexpected readback input transition")
    for cmd, value in [("clock_transition", 10), ("load", 1)]:
        if not re.search(rf"set_{cmd} .*? {value}(?:\.0+)? ", actual):
            raise ValueError(f"Unexpected readback {cmd}")
    diagnostics = import_diagnostics(result)
    metrics = read_metrics(result)
    drc = drc_report(result / "drc.rpt")
    report = dict(period_ps=measured, metrics=metrics, drc=drc, diagnostics=diagnostics)
    (DATA / "physical.json").write_text(json.dumps(report, indent=2))
    errors = any(d["severity"] == "ERROR" for d in diagnostics["diagnostics"])
    if errors or diagnostics["discarded_geometry"] or drc["drc"] or not metrics["pass_physical"]:
        raise ValueError("Physical checks failed; see physical.json")
    return result / "analyze.v"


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
    simulate("readback", readback(task, top), True)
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
