[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# tensor-mac · Repair

Repair violations in a routed design while preserving its function and fixed geometry.

**240 min** · Base clock **1.500 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/) · [input-validation.json](input-validation.json)

In the workspace, the contract is named `README.md`.

Edit `benchmark/drv-fixing/tensor-mac-natural/solution.def` in the workspace. [Starter file](solution.def)

**Final scoring.** Clear all violations, then minimize changed net and cell records. [Search feedback and final scoring](../../../data/) can differ.

From the repository root, after [installing ASAP7](../../../tools/):

```bash
python3 metaeda.py init drv-fixing tensor-mac runs/tensor-mac-drv-fixing
cd runs/tensor-mac-drv-fixing
# Implement the design, then run the public check:
./check.sh
```
