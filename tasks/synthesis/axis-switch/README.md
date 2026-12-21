[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# axis-switch · Netlist

Build a gate netlist directly from the specification using ASAP7 cells.

**180 min** · Base clock **1.000 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc)

Workspace contract: `benchmark/synthesis/axis-switch/README.md`.

Start from the [Verilog interface](solution.v). Submit `benchmark/synthesis/axis-switch/solution.v`.

**Final scoring.** Minimize cell area without remapping the submitted gates. [Search feedback and final scoring](../../../data/) can differ.

After [setting up ASAP7 and the Docker image](../../../tools/), start at the repository root:

```bash
python3 metaeda.py init synthesis axis-switch runs/axis-switch-synthesis
cd runs/axis-switch-synthesis
# Implement the design, then run the public check:
./check.sh
```
