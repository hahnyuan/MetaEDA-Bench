[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# packet-switch · Netlist

Build a gate netlist directly from the specification using ASAP7 cells.

**240 min** · Base clock **1.500 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc)

In the workspace, the contract is named `README.md`.

Edit `benchmark/synthesis/packet-switch/solution.v` in the workspace. [Starter file](solution.v)

**Final scoring.** Minimize cell area without remapping the submitted gates. [Search feedback and final scoring](../../../data/) can differ.

From the repository root, after [installing ASAP7](../../../tools/):

```bash
python3 metaeda.py init synthesis packet-switch runs/packet-switch-synthesis
cd runs/packet-switch-synthesis
# Implement the design, then run the public check:
./check.sh
```
