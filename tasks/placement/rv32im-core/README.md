[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# rv32im-core · Placement

Place the supplied cells and I/O pins. The evaluator builds the clock tree and routes the design.

**240 min** · Base clock **1.500 ns** · Timing level **L1**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/)

Workspace contract: `benchmark/placement/rv32im-core/README.md`.

Start from [input.def](input.def). [solution.def](solution.def) is a submission placeholder. Submit `benchmark/placement/rv32im-core/solution.def`.

**Final scoring.** Minimize core area while meeting timing and design rules after routing. [Search feedback and final scoring](../../../data/) can differ.

After [setting up ASAP7 and the Docker image](../../../tools/), start at the repository root:

```bash
python3 metaeda.py init placement rv32im-core runs/rv32im-core-placement
cd runs/rv32im-core-placement
# Implement the design, then run the public check:
./check.sh
```
