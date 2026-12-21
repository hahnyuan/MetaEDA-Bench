"""Materialize the original task paths, without catalog cards or grader data."""

from pathlib import Path
import shutil
import time

from score import catalog

ROOT = Path(__file__).resolve().parents[1]
TASKS = ROOT / "tasks"
SUITE = ROOT / ".metaeda"
EVALUATOR = ROOT / "evaluator"


def task_path(stage, design):
    name = design + "-natural" if stage == "drv-fixing" else design
    return Path("benchmark", stage, name)


def prepare(stage, design, dest):
    row = catalog()[stage, design]
    if not (SUITE / "lib-ss").is_dir():
        raise ValueError("Install ASAP7 first: python3 metaeda.py fetch")
    dest.mkdir(parents=True, exist_ok=False)
    task = task_path(stage, design)
    source = TASKS / stage / design
    target = dest if stage == "end-to-end" else dest / task
    shutil.copytree(source, target, dirs_exist_ok=True, ignore=shutil.ignore_patterns("README.md"))
    if stage == "end-to-end":
        helpers = ["check.py"]
    else:
        (target / "contract.md").rename(target / "README.md")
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
    print(f"Deadline recorded in {dest / 'DEADLINE'} (not enforced locally).")
