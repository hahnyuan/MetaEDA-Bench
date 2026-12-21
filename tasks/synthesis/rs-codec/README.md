[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# rs-codec · Netlist

Build a gate netlist directly from the specification using ASAP7 cells.

**240 min** · Base clock **1.800 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc)

In the workspace, the contract is named `README.md`.

Edit `benchmark/synthesis/rs-codec/solution.v` in the workspace. [Starter file](solution.v)

**Final scoring.** Minimize cell area without remapping the submitted gates. [Search feedback and final scoring](../../../data/) can differ.

From the repository root, after [installing ASAP7](../../../tools/):

```bash
python3 metaeda.py init synthesis rs-codec runs/rs-codec-synthesis
cd runs/rs-codec-synthesis
# Implement the design, then run the public check:
./check.sh
```
