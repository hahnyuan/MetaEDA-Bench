[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# conv3x3 · Clock tree

Build and route the clock tree on a fixed placement. The evaluator routes the data nets.

**240 min** · Base clock **1.000 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/)

In the workspace, the contract is named `README.md`.

Edit `benchmark/cts/conv3x3/solution.def` in the workspace. [Starter file](solution.def)

**Final scoring.** Minimize clock wire length and via count. Residual violations at either checkpoint earn zero credit. [Search feedback and final scoring](../../../data/) can differ.

From the repository root, after [installing ASAP7](../../../tools/):

```bash
python3 metaeda.py init cts conv3x3 runs/conv3x3-cts
cd runs/conv3x3-cts
# Implement the design, then run the public check:
./check.sh
```
