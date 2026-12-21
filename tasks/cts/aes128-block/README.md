[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# aes128-block · Clock tree

Build and route the clock tree on a fixed placement. The evaluator routes the data nets.

**240 min** · Base clock **1.500 ns** · Timing level **L1**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/)

Workspace contract: `benchmark/cts/aes128-block/README.md`.

Start from [input.def](input.def). [solution.def](solution.def) is a submission placeholder. Submit `benchmark/cts/aes128-block/solution.def`.

**Final scoring.** Minimize clock wire length and via count. Residual violations at either checkpoint earn zero credit. [Search feedback and final scoring](../../../data/) can differ.

After [setting up ASAP7 and the Docker image](../../../tools/), start at the repository root:

```bash
python3 metaeda.py init cts aes128-block runs/aes128-block-cts
cd runs/aes128-block-cts
# Implement the design, then run the public check:
./check.sh
```
