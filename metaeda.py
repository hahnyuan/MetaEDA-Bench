#!/usr/bin/env python3
"""Stage one MetaEDA task and run public checks in a licensed Docker image."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request

from score import STAGES, catalog

ROOT = Path(__file__).resolve().parent
SUITE = ROOT / ".metaeda"
URL = "https://github.com/hahnyuan/MetaEDA-Bench/releases/download/v1.0.0/metaeda-suite.tar.gz"
DIGEST = "f0eb376d73a9267a0b1ff87a2ccadfc1e0b7c86075c0a993482f6241b9ae8da7"
MODES = {"rtl": ("rtl.v",), "cells": ("cells.v",), "physical": ("rtl.v", "cells.v", "top.def")}


def fetch(archive=None):
    """Verify the archive before extracting regular files into a new directory."""
    if SUITE.exists():
        raise FileExistsError(f"Already installed: {SUITE}")
    with tempfile.TemporaryDirectory(dir=ROOT) as temp:
        temp = Path(temp)
        if archive is None:
            archive = temp / "suite.tar.gz"
            with urllib.request.urlopen(URL, timeout=120) as src, archive.open("wb") as dst:
                shutil.copyfileobj(src, dst)
        with archive.open("rb") as stream:
            checksum = hashlib.sha256()
            for block in iter(lambda: stream.read(1024 * 1024), b""):
                checksum.update(block)
            if checksum.hexdigest() != DIGEST:
                raise ValueError("Unexpected suite checksum; check the release version")
            stream.seek(0)
            with tarfile.open(fileobj=stream, mode="r:gz") as tar:
                for entry in tar:
                    path = Path(entry.name)
                    if not entry.isfile() or path.is_absolute() or ".." in path.parts:
                        raise ValueError(f"Unexpected archive entry: {entry.name}")
                    target = temp / "suite" / path
                    target.parent.mkdir(parents=True, exist_ok=True)
                    with tar.extractfile(entry) as src, target.open("xb") as dst:
                        shutil.copyfileobj(src, dst)
        suite = temp / "suite"
        ss = suite / "lib-ss"
        ss.mkdir()
        for lib in (suite / "lib-cache").glob("*/*_SS_*.lib"):
            (ss / lib.name).symlink_to(Path("..") / lib.relative_to(suite))
        for stage, design in catalog():
            if not (suite / task_path(stage, design) / "TASK.md").is_file():
                raise ValueError(f"Bundle missing {stage}/{design}")
        (temp / "suite").rename(SUITE)
    print(f"Installed {len(catalog())} tasks in {SUITE}")


def task_path(stage, design):
    name = design + "-natural" if stage == "drv-fixing" else design
    return Path("benchmark", stage, name)


def prepare(stage, design, dest):
    row = catalog()[stage, design]
    dest.mkdir(parents=True, exist_ok=False)
    task = task_path(stage, design)
    if stage == "end-to-end":
        shutil.copytree(SUITE / task, dest, dirs_exist_ok=True)
        helpers = ["check.py"]
    else:
        shutil.copytree(SUITE / task, dest / task)
        shutil.copyfile(dest / task / "TASK.md", dest / "TASK.md")
        helpers = ["check.sh"]
        if stage == "placement":
            helpers.append("floorplan.sh")
    for helper in helpers:
        (dest / helper).symlink_to(ROOT / "metaeda.py")
    env = dest / "env"
    env.mkdir()
    for name, source in {"asap7": "env/asap7", "asap7-cells": "asap7-cells",
                         "asap7-lib": "lib-ss", "asap7-lib-ss": "lib-ss"}.items():
        (env / name).symlink_to(SUITE / source, target_is_directory=True)
    (dest / ".task").write_text(f"{stage} {design}\n")
    deadline = time.time() + 60 * int(row["minutes"])
    (dest / "DEADLINE").write_text(time.strftime("%Y-%m-%d %H:%M:%S UTC\n", time.gmtime(deadline)))
    print(f"Read {dest / 'TASK.md'} · {row['minutes']} minutes · L{row['level']}")


def mounts(stage, design, scratch):
    """Build the trusted task tree separately from the writable submission."""
    task = task_path(stage, design)
    checks = SUITE / "checks"
    context = checks / stage / task.name
    task_dir = scratch / task
    task_dir.mkdir(parents=True)
    for name in ("timing.sdc", "input.def", "design.v", "constraints", "ports.v"):
        path = SUITE / task / name
        if path.is_dir():
            shutil.copytree(path, task_dir / name)
        elif path.is_file():
            shutil.copyfile(path, task_dir / name)
    shutil.copyfile(checks / "testbenches" / f"{design}.v", task_dir / "testbench.v")
    if (context / "baseline.json").exists():
        shutil.copyfile(context / "baseline.json", task_dir / "reference.json")
    yield task_dir, f"/work/{task}"
    yield SUITE / "eval", "/work/eval"
    yield SUITE / "env", "/work/env"
    yield SUITE / "lib-cache", "/cache"
    yield ROOT / "evaluate.py", "/evaluate.py"
    if stage != "end-to-end":
        yield context / "conditions.json", "/conditions.json"
        for script in ("gate.py", "logic.py", "stress.py"):
            yield checks / script, f"/supp/{script}"
        profiles = json.loads((checks / "profiles.json").read_text())
        for target, profile in profiles.get(f"{stage}/{task.name}", {}).items():
            yield SUITE / "profiles" / profile, f"/work/{target}"


def check(work, args, floorplan=False):
    stage, design = (work / ".task").read_text().split()
    if (stage, design) not in catalog():
        raise ValueError("Unknown workspace")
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
            shutil.copyfile(path, incoming / name)
        reports = work / "reports"
        if reports.is_symlink():
            raise ValueError("reports must be a local directory")
        reports.mkdir(exist_ok=True)
        output = Path(tempfile.mkdtemp(dir=reports, prefix="check-"))
        cmd = ["docker", "run", "--rm", "--init", "--user", f"{os.getuid()}:{os.getgid()}",
               "-w", "/work", "-e", "HOME=/tmp", "-e", "HOLDOUT=0",
               "-e", "PYTHONDONTWRITEBYTECODE=1", "-e", "DATAPATH_BENCH_PDK_CACHE=/cache"]
        for key in ("CDS_LIC_FILE", "MGLS_LICENSE_FILE", "SALT_LICENSE_SERVER"):
            if key in os.environ:
                cmd += ["-e", key]
        for src, dst in mounts(stage, design, scratch):
            if not src.exists():
                raise FileNotFoundError(f"Missing evaluator input: {src}")
            cmd += ["--mount", f"type=bind,src={src},dst={dst},readonly"]
        cmd += ["-v", f"{incoming}:/in:ro", "-v", f"{output}:/work/data",
                image, "python3", "/evaluate.py", stage, task.name, *options]
        print(f"Reports: {output}", flush=True)
        result = subprocess.run(cmd)
        for path in output.glob("*/*/runs/public/summary.json"):
            report = json.loads(path.read_text())
            summary = {k: report[k] for k in ("error", "metrics", "core_area", "area", "conditions")
                       if k in report}
            if "analysis" in report and isinstance(report["analysis"], dict):
                summary["analysis"] = report["analysis"].get("metrics")
            if "drc_clean" in report:
                summary.update(drc_clean=report["drc_clean"], geometry_score=report.get("score"))
            print("METRICS=" + json.dumps(summary))
        if result.returncode:
            print("STATUS=FAIL")
            result.check_returncode()
        if floorplan:
            shutil.copyfile(output / "floorplan/place/input.def", destination)
        print("STATUS=PASS")


def main():
    tool = Path(sys.argv[0]).name
    if tool in ("check.sh", "floorplan.sh", "check.py"):
        check(Path.cwd(), sys.argv[1:], tool == "floorplan.sh")
        return

    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="command", required=True)
    download = actions.add_parser("fetch", help="install the release bundle once")
    download.add_argument("archive", type=Path, nargs="?", help="optional local archive")
    actions.add_parser("list", help="list the 105 tasks and their time limits")
    init = actions.add_parser("init", help="create a workspace for one task")
    init.add_argument("stage", choices=STAGES)
    init.add_argument("design", choices=sorted({d for _, d in catalog()}))
    init.add_argument("dest", type=Path)
    args = parser.parse_args()
    if args.command == "list":
        for (stage, design), task in catalog().items():
            print(f"{stage:13} {design:18} {task['minutes']:>3} min   L{task['level']}")
    elif args.command == "fetch":
        fetch(args.archive)
    elif not SUITE.is_dir():
        parser.error("Install the task bundle first: python3 metaeda.py fetch")
    else:
        prepare(args.stage, args.design, args.dest)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
    except (ValueError, OSError, tarfile.TarError) as error:
        sys.exit(str(error))
