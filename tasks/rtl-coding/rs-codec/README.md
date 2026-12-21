[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# rs-codec · RTL

Write synthesizable RTL that meets the cycle-by-cycle interface contract.

**60 min** · Base clock **1.800 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc)

Workspace contract: `benchmark/rtl-coding/rs-codec/README.md`.

Start from the [Verilog interface](solution.v). Submit `benchmark/rtl-coding/rs-codec/solution.v`.

**Final scoring.** Minimize cell area after Genus maps the RTL. [Search feedback and final scoring](../../../data/) can differ.

After [setting up ASAP7 and the Docker image](../../../tools/), start at the repository root:

```bash
python3 metaeda.py init rtl-coding rs-codec runs/rs-codec-rtl-coding
cd runs/rs-codec-rtl-coding
# Implement the design, then run the public check:
./check.sh
```
