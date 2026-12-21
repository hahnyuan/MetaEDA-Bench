[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# rvx-uart · Repair

Repair violations in a routed design while preserving its function and fixed geometry.

**180 min** · Base clock **1.000 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/) · [input-validation.json](input-validation.json)

Workspace contract: `benchmark/drv-fixing/rvx-uart-natural/README.md`.

Start from [input.def](input.def). [solution.def](solution.def) is a submission placeholder. Submit `benchmark/drv-fixing/rvx-uart-natural/solution.def`.

**Final scoring.** Clear all violations, then minimize changed net and cell records. [Search feedback and final scoring](../../../data/) can differ.

After [setting up ASAP7 and the Docker image](../../../tools/), start at the repository root:

```bash
python3 metaeda.py init drv-fixing rvx-uart runs/rvx-uart-drv-fixing
cd runs/rvx-uart-drv-fixing
# Implement the design, then run the public check:
./check.sh
```
