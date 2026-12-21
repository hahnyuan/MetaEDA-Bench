[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# packet-switch · RTL

Write synthesizable RTL that meets the cycle-by-cycle interface contract.

**60 min** · Base clock **1.500 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc)

In the workspace, the contract is named `README.md`.

Edit `benchmark/rtl-coding/packet-switch/solution.v` in the workspace. [Starter file](solution.v)

**Final scoring.** Minimize cell area after Genus maps the RTL. [Search feedback and final scoring](../../../data/) can differ.

From the repository root, after [installing ASAP7](../../../tools/):

```bash
python3 metaeda.py init rtl-coding packet-switch runs/packet-switch-rtl-coding
cd runs/packet-switch-rtl-coding
# Implement the design, then run the public check:
./check.sh
```
