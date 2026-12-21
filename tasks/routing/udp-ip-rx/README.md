[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# udp-ip-rx · Routing

Route the signal nets without moving cells, pins or clock wires.

**240 min** · Base clock **1.000 ns** · Timing level **L2**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [design.v](design.v) · [input.def](input.def) · [constraints/](constraints/)

In the workspace, the contract is named `README.md`.

Edit `benchmark/routing/udp-ip-rx/solution.def` in the workspace. [Starter file](solution.def)

**Final scoring.** Minimize signal wire length and via count. Residual geometric violations allow partial credit only after all hard checks pass. [Search feedback and final scoring](../../../data/) can differ.

From the repository root, after [installing ASAP7](../../../tools/):

```bash
python3 metaeda.py init routing udp-ip-rx runs/udp-ip-rx-routing
cd runs/udp-ip-rx-routing
# Implement the design, then run the public check:
./check.sh
```
