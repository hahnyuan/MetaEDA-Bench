[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# tensor-mac · Routing

Route the signal nets without moving cells, pins or clock wires.

**240 min** · Base clock **1.500 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/)

In the workspace, the contract is named `README.md`.

Edit `benchmark/routing/tensor-mac/solution.def` in the workspace. [Starter file](solution.def)

**Final scoring.** Minimize signal wire length and via count. Residual geometric violations allow partial credit only after all hard checks pass. [Search feedback and final scoring](../../../data/) can differ.

From the repository root, after [installing ASAP7](../../../tools/):

```bash
python3 metaeda.py init routing tensor-mac runs/tensor-mac-routing
cd runs/tensor-mac-routing
# Implement the design, then run the public check:
./check.sh
```
