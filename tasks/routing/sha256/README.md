[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# sha256 · Routing

Route the signal nets without moving cells, pins or clock wires.

**240 min** · Base clock **1.500000000 ns** · Timing level **L0**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/)

Workspace contract: `benchmark/routing/sha256/README.md`.

Start from [input.def](input.def). [solution.def](solution.def) is a submission placeholder. Submit `benchmark/routing/sha256/solution.def`.

**Final scoring.** Minimize signal wire length and via count. Residual geometric violations allow partial credit only after all hard checks pass. [Search feedback and final scoring](../../../data/) can differ.

After [setting up ASAP7 and the Docker image](../../../tools/), start at the repository root:

```bash
python3 metaeda.py init routing sha256 runs/sha256-routing
cd runs/sha256-routing
# Implement the design, then run the public check:
./check.sh
```
