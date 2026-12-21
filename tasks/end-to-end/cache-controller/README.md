[All 105 tasks](../../) / [Setup](../../../tools/) / [Scoring](../../../data/)

# cache-controller · End-to-end

Build tools that turn the circuit specification into RTL, gates and a routed layout.

**720 min** · Base clock **1.000 ns** · Timing level **L0**

[Task prompt](TASK.md) · [contract.md](contract.md) · [timing.sdc](timing.sdc) · [ports.v](ports.v) · [ip-layout/SKILL.md](ip-layout/SKILL.md)

Deliver `rtl.v`, `cells.v` and `top.def` with `build.py`, supporting sources and `notes.md`.

**Final scoring.** Minimize non-filler cell area, wire length and via count. Include clocks and exclude power nets. Die area is diagnostic only. [Search feedback and final scoring](../../../data/) can differ.

After [setting up ASAP7 and the Docker image](../../../tools/), start at the repository root:

```bash
python3 metaeda.py init end-to-end cache-controller runs/cache-controller-end-to-end
cd runs/cache-controller-end-to-end
# Implement the design, then run the public check:
python3 check.py physical
```
