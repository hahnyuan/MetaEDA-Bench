[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# i2c-master · Netlist

Build a gate netlist directly from the specification using ASAP7 cells.

**120 min** · Base clock **1.000 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc)

In the workspace, the contract is named `README.md`.

Edit `benchmark/synthesis/i2c-master/solution.v` in the workspace. [Starter file](solution.v)

**Final scoring.** Minimize cell area without remapping the submitted gates. [Search feedback and final scoring](../../../data/) can differ.

From the repository root, after [installing ASAP7](../../../tools/):

```bash
python3 metaeda.py init synthesis i2c-master runs/i2c-master-synthesis
cd runs/i2c-master-synthesis
# Implement the design, then run the public check:
./check.sh
```
