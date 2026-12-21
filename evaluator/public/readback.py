"""Reconcile nanosecond constraints with the picosecond Innovus readback flow."""

import json
import re
import shutil

from common import digest
from correspondence import check_correspondence
from innovus import stages
from physical.def_file import Def, routing_layers
from physical.metrics import read_metrics
from physical.native import import_diagnostics
from physical.scoring import drc_report


def convert_timing(out):
    # The readback flow uses picoseconds. The supplied I/O delays are zero.
    timing = out / "inputs/timing.sdc"
    original = timing.read_text()
    match = re.search(r"-period ([0-9.]+) ", original)
    if (not match or original.count("-period ") != 1 or original.count("transition 0.01 ") != 2
            or any(" 0.0 " not in line for line in original.splitlines() if "_delay " in line)):
        raise ValueError("Unexpected base SDC format")
    period = match[1]
    ps = float(period) * 1000
    converted = original.replace("set_units -time ns", "set_units -time ps")
    converted = converted.replace("-period " + period + " ", f"-period {ps} ")
    timing.write_text(converted.replace("transition 0.01 ", "transition 10.0 "))
    return ps


def instrument(out):
    script = out / "scripts/analyze.tcl"
    text = script.read_text()
    for marker in ("source $scripts/connectivity.tcl", "    puts $metrics"):
        if text.count(marker) != 1:
            raise ValueError(f"Expected one {marker!r} in the analysis template")
    script.write_text(text.replace(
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
    timing = out / "inputs/timing.sdc"
    manifest = out / "manifest.json"
    info = json.loads(manifest.read_text())
    info["scripts"]["analyze.tcl"] = digest(script)
    info["inputs"]["timing.sdc"] = digest(timing)
    manifest.write_text(json.dumps(info, indent=2))


def verify_timing(actual, ps):
    match = re.search(r"create_clock .*?-period ([0-9.]+)", actual)
    if not match:
        raise ValueError("Missing readback clock period")
    measured = float(match[1])
    if not abs(measured - ps) < 0.0011:
        raise ValueError("Readback changed the clock period")
    if not re.search(r"set_input_transition 10(?:\.0+)? ", actual):
        raise ValueError("Unexpected readback input transition")
    for cmd, value in [("clock_transition", 10), ("load", 1)]:
        if not re.search(rf"set_{cmd}\s+(?:[^\n]*?\s+)?{value}(?:\.0+)? ", actual):
            raise ValueError(f"Unexpected readback {cmd}")
    return measured


def readback(task, top, incoming, data):
    """Import the submitted DEF, never place, route or repair it."""
    layout = Def.read(incoming / "top.def")
    # Cache an absent VIAS section too, to avoid scanning the DEF for every token.
    layout._sections["VIAS"] = layout.section("VIAS")
    routing_layers(layout)
    if layout.design != top or layout.units != 4000:
        raise ValueError("Expected the specified top and 4,000 database units per micrometre")
    check_correspondence(layout, task / "ports.v", (incoming / "cells.v").read_text())
    out = data / "pnr"
    out.mkdir()
    stages.prepare(out, netlist=incoming / "cells.v", sdc=task / "timing.sdc", top=top,
                   mode="analysis", candidate=incoming / "top.def", constraints=out / "scripts/mmmc.tcl")
    ps = convert_timing(out)
    (out / "extract").mkdir()
    shutil.copyfile(incoming / "cells.v", out / "extract/design.v")

    instrument(out)
    stages.stage(out, "analyze")
    result = out / "analyze"
    actual = (result / "analyze.sdc").read_text()
    measured = verify_timing(actual, ps)
    diagnostics = import_diagnostics(result)
    metrics = read_metrics(result)
    drc = drc_report(result / "drc.rpt")
    report = dict(period_ps=measured, metrics=metrics, drc=drc, diagnostics=diagnostics)
    (data / "physical.json").write_text(json.dumps(report, indent=2))
    errors = any(d["severity"] == "ERROR" for d in diagnostics["diagnostics"])
    if errors or diagnostics["discarded_geometry"] or drc["drc"] or not metrics["pass_physical"]:
        raise ValueError("Physical checks failed; see physical.json")
    return result / "analyze.v"
