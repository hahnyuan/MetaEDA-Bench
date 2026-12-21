[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# aes128-block · Placement

Place the supplied cells and I/O pins. The evaluator builds the clock tree and routes the design.

**240 min** · Base clock **1.500 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/)

In the workspace, the contract is named `README.md`.

Edit `benchmark/placement/aes128-block/solution.def` in the workspace. [Starter file](solution.def)

**Final scoring.** Minimize core area while meeting timing and design rules after routing. [Search feedback and final scoring](../../../data/) can differ.

From the repository root, after [installing ASAP7](../../../tools/):

```bash
python3 metaeda.py init placement aes128-block runs/aes128-block-placement
cd runs/aes128-block-placement
# Implement the design, then run the public check:
./check.sh
```
