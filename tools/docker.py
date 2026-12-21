"""Build a read-only task tree from Git and launch an isolated tool process."""

import json
import os
import shutil
import subprocess

from .workspace import EVALUATOR, SUITE, TASKS, task_path


def mounts(stage, design, scratch):
    """Build the trusted task tree separately from the writable submission."""
    task = task_path(stage, design)
    checks = EVALUATOR / "checks"
    context = checks / stage / task.name
    task_dir = scratch / task
    task_dir.mkdir(parents=True)
    for name in ("timing.sdc", "input.def", "design.v", "constraints", "ports.v"):
        path = TASKS / stage / design / name
        if path.is_dir():
            shutil.copytree(path, task_dir / name)
        elif path.is_file():
            shutil.copyfile(path, task_dir / name)
    shutil.copyfile(checks / "testbenches" / f"{design}.v", task_dir / "testbench.v")
    if (context / "baseline.json").exists():
        shutil.copyfile(context / "baseline.json", task_dir / "reference.json")
    yield task_dir, f"/work/{task}"
    yield EVALUATOR / "eval", "/work/eval"
    for name in ("pdk.py", "sources.py", "asap7.json"):
        yield EVALUATOR / "env" / name, f"/work/env/{name}"
    yield SUITE / "env/asap7", "/work/env/asap7"
    yield SUITE / "lib-cache", "/cache"
    yield EVALUATOR / "public", "/public"
    if stage != "end-to-end":
        yield context / "conditions.json", "/conditions.json"
        for script in ("gate.py", "logic.py", "stress.py"):
            yield checks / script, f"/supp/{script}"
        profiles = json.loads((checks / "profiles.json").read_text())
        for target, profile in profiles.get(f"{stage}/{task.name}", {}).items():
            yield EVALUATOR / "profiles" / profile, f"/work/{target}"


def run(image, stage, design, scratch, output, options):
    incoming = scratch / "in"
    task = task_path(stage, design)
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
            image, "python3", "/public/evaluate.py", stage, task.name, *options]
    return subprocess.run(cmd)
