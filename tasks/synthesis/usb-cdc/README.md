[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# usb-cdc · Netlist

Build a gate netlist directly from the specification using ASAP7 cells.

**240 min** · Base clock **20.833333333 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc)

Workspace contract: `benchmark/synthesis/usb-cdc/README.md`.

Start from the [Verilog interface](solution.v). Submit `benchmark/synthesis/usb-cdc/solution.v`.

**Final scoring.** Minimize cell area without remapping the submitted gates. [Search feedback and final scoring](../../../data/) can differ.

After [setting up ASAP7 and the Docker image](../../../tools/), start at the repository root:

```bash
python3 metaeda.py init synthesis usb-cdc runs/usb-cdc-synthesis
cd runs/usb-cdc-synthesis
# Implement the design, then run the public check:
./check.sh
```
