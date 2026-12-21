[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# rv32i-core · Netlist

Build a gate netlist directly from the specification using ASAP7 cells.

**240 min** · Base clock **1.500 ns** · Timing level **L0**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc)

Workspace contract: `benchmark/synthesis/rv32i-core/README.md`.

Start from the [Verilog interface](solution.v). Submit `benchmark/synthesis/rv32i-core/solution.v`.

**Final scoring.** Minimize cell area without remapping the submitted gates. [Search feedback and final scoring](../../../data/) can differ.

After [setting up ASAP7 and the Docker image](../../../tools/), start at the repository root:

```bash
python3 metaeda.py init synthesis rv32i-core runs/rv32i-core-synthesis
cd runs/rv32i-core-synthesis
# Implement the design, then run the public check:
./check.sh
```
