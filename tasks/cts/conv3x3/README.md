[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# conv3x3 · Clock tree

Build and route the clock tree on a fixed placement. The evaluator routes the data nets.

**240 min** · Base clock **1.000 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/)

Workspace contract: `benchmark/cts/conv3x3/README.md`.

Start from [input.def](input.def). [solution.def](solution.def) is a submission placeholder. Submit `benchmark/cts/conv3x3/solution.def`.

**Final scoring.** Minimize clock wire length and via count. Residual violations at either checkpoint earn zero credit. [Search feedback and final scoring](../../../data/) can differ.

After [setting up ASAP7 and the Docker image](../../../tools/), start at the repository root:

```bash
python3 metaeda.py init cts conv3x3 runs/conv3x3-cts
cd runs/conv3x3-cts
# Implement the design, then run the public check:
./check.sh
```
