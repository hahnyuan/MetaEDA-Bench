"""Regenerate the GitHub task index and the landing page for each task."""

import re

from score import STAGES, catalog
from .workspace import TASKS, task_path

# Stage, deliverable and optimization target describe different parts of a task.
STAGE = {
    "rtl-coding": ("RTL", "Write synthesizable RTL that meets the cycle-by-cycle interface contract.",
                   "Minimize cell area after Genus maps the RTL."),
    "synthesis": ("Netlist", "Build a gate netlist directly from the specification using ASAP7 cells.",
                  "Minimize cell area without remapping the submitted gates."),
    "placement": ("Placement", "Place the supplied cells and I/O pins. The evaluator builds the clock tree and routes the design.",
                  "Minimize core area while meeting timing and design rules after routing."),
    "cts": ("Clock tree", "Build and route the clock tree on a fixed placement. The evaluator routes the data nets.",
            "Minimize clock wire length and via count. Residual violations at either checkpoint earn zero credit."),
    "routing": ("Routing", "Route the signal nets without moving cells, pins or clock wires.",
                "Minimize signal wire length and via count. Residual geometric violations allow partial credit only after all hard checks pass."),
    "drv-fixing": ("Repair", "Repair violations in a routed design while preserving its function and fixed geometry.",
                   "Clear all violations, then minimize changed net and cell records."),
    "end-to-end": ("End-to-end", "Build tools that turn the circuit specification into RTL, gates and a routed layout.",
                   "Minimize non-filler cell area, wire length and via count. Include clocks and exclude power nets. Die area is diagnostic only."),
}

def card(stage, design, task):
    label, objective, cost = STAGE[stage]
    folder = TASKS / stage / design
    period = re.search(r"-period\s+([\d.]+)", (folder / "timing.sdc").read_text())[1]
    inputs = ["contract.md", "timing.sdc"]
    if stage == "end-to-end":
        inputs += ["ports.v", "ip-layout/SKILL.md"]
        output = "Deliver `rtl.v`, `cells.v` and `top.def` with `build.py`, supporting sources and `notes.md`."
        check = "python3 check.py physical"
    else:
        if stage not in ("rtl-coding", "synthesis"):
            inputs += ["design.v", "input.def", "constraints/"]
        if stage == "drv-fixing":
            inputs.append("input-validation.json")
        candidate = "solution.v" if stage in ("rtl-coding", "synthesis") else "solution.def"
        if candidate == "solution.def":
            output = "Start from [input.def](input.def). [solution.def](solution.def) is a submission placeholder."
        else:
            output = "Start from the [Verilog interface](solution.v)."
        output += f" Submit `{task_path(stage, design) / candidate}`."
        check = "./check.sh"
    links = " · ".join(f"[{name}]({name})" for name in inputs)
    if stage != "end-to-end":
        links += f"\n\nWorkspace contract: `{task_path(stage, design) / 'README.md'}`."
    run = f"runs/{design}-{stage}"
    return f"""[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# {design} · {label}

{objective}

**{task['minutes']} min** · Base clock **{period} ns** · Timing level **L{task['level']}**

[Task prompt](TASK.md) · {links}

{output}

**Final scoring.** {cost} [Search feedback and final scoring](../../../data/) can differ.

After [setting up ASAP7 and the Docker image](../../../tools/), start at the repository root:

```bash
python3 metaeda.py init {stage} {design} {run}
cd {run}
# Implement the design, then run the public check:
{check}
```
"""


def pages():
    tasks = catalog()
    labels = [STAGE[stage][0] for stage in STAGES]
    lines = [
        "# 105 design tasks",
        "",
        "Choose a circuit and a stage. Each cell opens a self-contained task page.",
        "Times are wall-clock budgets in **minutes**, including checks.",
        "",
        "[Run a task](../tools/) · [Compare scoring rules](../data/) · [Back to MetaEDA-Bench](../)",
        "",
        "| Circuit | " + " | ".join(labels) + " |",
        "|:--|" + "--:|" * len(STAGES),
    ]
    for design in sorted({d for _, d in tasks}):
        cells = []
        for stage in STAGES:
            task = tasks[stage, design]
            cells.append(f"[{task['minutes']}]({stage}/{design}/)")
            yield TASKS / stage / design / "README.md", card(stage, design, task)
        lines.append(f"| **{design}** | " + " | ".join(cells) + " |")
    yield TASKS / "README.md", "\n".join(lines) + "\n"


if __name__ == "__main__":
    for path, content in pages():
        path.write_text(content, encoding="utf-8")
