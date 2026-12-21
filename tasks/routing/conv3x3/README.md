[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# conv3x3 · Routing

Route the signal nets without moving cells, pins or clock wires.

**240 min** · Base clock **1.000 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/)

In the workspace, the contract is named `README.md`.

Edit `benchmark/routing/conv3x3/solution.def` in the workspace. [Starter file](solution.def)

**Final scoring.** Minimize signal wire length and via count. Residual geometric violations allow partial credit only after all hard checks pass. [Search feedback and final scoring](../../../data/) can differ.

From the repository root, after [installing ASAP7](../../../tools/):

```bash
python3 metaeda.py init routing conv3x3 runs/conv3x3-routing
cd runs/conv3x3-routing
# Implement the design, then run the public check:
./check.sh
```
