[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# packet-switch · Clock tree

Build and route the clock tree on a fixed placement. The evaluator routes the data nets.

**240 min** · Base clock **1.500 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/)

Workspace contract: `benchmark/cts/packet-switch/README.md`.

Start from [input.def](input.def). [solution.def](solution.def) is a submission placeholder. Submit `benchmark/cts/packet-switch/solution.def`.

**Final scoring.** Minimize clock wire length and via count. Residual violations at either checkpoint earn zero credit. [Search feedback and final scoring](../../../data/) can differ.

After [setting up ASAP7 and the Docker image](../../../tools/), start at the repository root:

```bash
python3 metaeda.py init cts packet-switch runs/packet-switch-cts
cd runs/packet-switch-cts
# Implement the design, then run the public check:
./check.sh
```
