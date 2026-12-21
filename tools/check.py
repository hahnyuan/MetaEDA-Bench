"""Select candidate files, validate submissions and run a local public check."""

import os
from pathlib import Path
import re
import shutil
import tempfile

from score import catalog
from . import docker
from .reports import show
from .workspace import task_path

MODES = {"rtl": ("rtl.v",), "cells": ("cells.v",), "physical": ("rtl.v", "cells.v", "top.def")}
NON_DESIGN = re.compile(
    rb"\x60\s*include|\$(?:system|fopen|fwrite|readmem\w*|finish|display|stop)\b"
    rb"|(?<![\w$])(?:initial|specify|force|bind)(?![\w$])"
)


def validate_submission(design, path):
    """Apply the original end-to-end file limits and design-only Verilog filter."""
    limit = 40_000_000 if design in {"rv32im-core", "rvx-uart", "i2c-master"} else 160_000_000
    if not 0 < path.stat().st_size <= limit:
        raise ValueError(f"{path.name} must contain between 1 and {limit} bytes")
    if path.suffix == ".v":
        source = re.sub(rb"//[^\n]*|/\*.*?\*/", b" ", path.read_bytes(), flags=re.S)
        if NON_DESIGN.search(source):
            raise ValueError(f"Expected design-only Verilog in {path.name}")


def candidates(stage, design, work, args, floorplan):
    destination = None
    task = task_path(stage, design)
    options = []
    if floorplan:
        if stage != "placement" or len(args) not in (2, 3):
            raise ValueError("Usage: ./floorplan.sh WIDTH_UM HEIGHT_UM [OUT.def]")
        options = args[:2]
        if not all(0 < float(x) < 1e6 for x in options):
            raise ValueError("Use positive dimensions in micrometres")
        destination = work / (args[2] if len(args) == 3 else "floorplan.def")
        if destination.is_symlink() or not destination.resolve().is_relative_to(work):
            raise ValueError("Floorplan output must be a file in this workspace")
        if not destination.parent.is_dir() or destination.is_dir():
            raise ValueError("Choose a file in an existing workspace directory")
        inputs = {}
    elif stage == "end-to-end":
        if len(args) not in (1, 2) or args[0] not in MODES:
            raise ValueError("Usage: python3 check.py {rtl,cells,physical} [DIRECTORY]")
        options = args[:1]
        folder = work / args[1] if len(args) == 2 else work
        inputs = {name: folder / name for name in MODES[args[0]]}
    else:
        if len(args) > 1:
            raise ValueError("Usage: ./check.sh [CANDIDATE]")
        ext = "v" if stage in ("rtl-coding", "synthesis") else "def"
        source = work / args[0] if args else work / task / ("solution." + ext)
        inputs = {"candidate." + ext: source}
    return inputs, options, destination


def check(work, args, floorplan=False):
    stage, design = (work / ".task").read_text().split()
    if (stage, design) not in catalog():
        raise ValueError("Unknown workspace")
    inputs, options, destination = candidates(stage, design, work, args, floorplan)
    image = os.environ.get("METAEDA_IMAGE")
    if not image:
        raise ValueError("Set METAEDA_IMAGE to your licensed evaluator image")
    with tempfile.TemporaryDirectory() as temp:
        scratch = Path(temp)
        incoming = scratch / "in"
        incoming.mkdir()
        for name, path in inputs.items():
            if not path.is_file() or path.is_symlink() or not path.resolve().is_relative_to(work):
                raise ValueError(f"Expected a regular file inside this workspace: {path}")
            if stage == "end-to-end":
                validate_submission(design, path)
            shutil.copyfile(path, incoming / name)
        reports = work / "reports"
        if reports.is_symlink():
            raise ValueError("reports must be a local directory")
        reports.mkdir(exist_ok=True)
        output = Path(tempfile.mkdtemp(dir=reports, prefix="check-"))
        print(f"Reports: {output}", flush=True)
        result = docker.run(image, stage, design, scratch, output, options)
        if floorplan and not result.returncode:
            shutil.copyfile(output / "floorplan/place/input.def", destination)
        show(stage, output, result.returncode)
        result.check_returncode()
