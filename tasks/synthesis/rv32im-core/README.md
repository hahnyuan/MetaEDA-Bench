[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# rv32im-core · Netlist

Build a gate netlist directly from the specification using ASAP7 cells.

**240 min** · Base clock **1.500 ns** · Timing level **L1**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc)

In the workspace, the contract is named `README.md`.

Edit `benchmark/synthesis/rv32im-core/solution.v` in the workspace. [Starter file](solution.v)

**Final scoring.** Minimize cell area without remapping the submitted gates. [Search feedback and final scoring](../../../data/) can differ.

From the repository root, after [installing ASAP7](../../../tools/):

```bash
python3 metaeda.py init synthesis rv32im-core runs/rv32im-core-synthesis
cd runs/rv32im-core-synthesis
# Implement the design, then run the public check:
./check.sh
```
