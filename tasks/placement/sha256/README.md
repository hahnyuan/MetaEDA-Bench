[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# sha256 · Placement

Place the supplied cells and I/O pins. The evaluator builds the clock tree and routes the design.

**240 min** · Base clock **1.500000000 ns** · Timing level **L0**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/)

In the workspace, the contract is named `README.md`.

Edit `benchmark/placement/sha256/solution.def` in the workspace. [Starter file](solution.def)

**Final scoring.** Minimize core area while meeting timing and design rules after routing. [Search feedback and final scoring](../../../data/) can differ.

From the repository root, after [installing ASAP7](../../../tools/):

```bash
python3 metaeda.py init placement sha256 runs/sha256-placement
cd runs/sha256-placement
# Implement the design, then run the public check:
./check.sh
```
