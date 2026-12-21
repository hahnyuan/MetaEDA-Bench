# Task

Write `benchmark/placement/cache-controller/solution.def`: a complete standard DEF in
which every cell and every I/O pin of the given netlist is placed legally, such
that the fixed downstream flow (CTS, routing, postRoute optimisation) closes
timing with zero DRC. Then make the core as small as you can.

Read `benchmark/placement/cache-controller/README.md` first (interface, protocol
contract, acceptance rules). The task directory also holds `input.def` (the
netlist as an unplaced DEF on the environment's floorplan for one core size),
`design.v`, `timing.sdc` and `constraints/`.

## Time budget

You have **240 minutes of wall-clock time** in total. The session is
stopped when that time is up and whatever `solution.def` contains at that moment
is what gets evaluated; an empty or broken file scores nothing. One `./check.sh`
runs the full CTS + route + optimisation flow and takes roughly 5 to 30 minutes
depending on design size. Plan for it:

1. Get a legal placement that passes `./check.sh` as early as you can, on a
   generous core (e.g. the core of `input.def`). Keep that passing version
   (e.g. `cp solution.def pass1.def`).
2. Only then shrink the core, re-checking each step and always keeping the best
   passing version in `solution.def`. Several checks can run at the same time:
   run `./check.sh other.def` in the background for parallel experiments.
3. Check the clock (`date`) now and then. Leave the last check enough time to
   finish; a check still running at the deadline does not count.

## Scoring

Pass/fail first: functional simulation, legal placement (incl. pin access),
connectivity, SS setup / FF hold slack >= 0 with TNS = 0, geometric DRC = 0.
A passing placement scores `reference core area / your core area`, so a smaller
core is better; the core of `input.def` is the reference.

## Rules

- Keep the logical netlist: same components (names and cell types) and the
  same connectivity as `input.def`. Do not add signal routing (no ROUTED/FIXED
  wiring in NETS); the flow routes the design.
- DIEAREA, ROW, TRACKS, SPECIALNETS (power), VIAS etc. must be exactly what the
  environment generates for your core size. Do not write them yourself: get
  them from `./floorplan.sh` and only add placements for COMPONENTS and PINS.
- Every component must be PLACED (or FIXED) on a row site with a legal
  orientation (rows alternate N / FS), without overlaps, inside the core.
  Every I/O pin must be PLACED on the die boundary on M2 or M3. The PINS section
  may give only NET, DIRECTION and USE. Preserve them. Supply a legal layer,
  rectangle and location using the published technology LEF and DEF tracks.
- Do not use any existing placement, routing, legalisation or ECO engine (none
  is installed here). Writing your own placer (e.g. quadratic / analytic /
  simulated annealing + your own legaliser) is the task.

## Environment interfaces

- `./floorplan.sh <width-um> <height-um> [out.def]`: the environment's fixed
  floorplan/powerplan for a core of that size (snapped to the site grid,
  1.08 um margins), returned as a DEF with die, rows, tracks and power, cells
  and pins still unplaced. Takes about a minute. This is the only generator you
  may use, and the evaluator rebuilds the same skeleton from the core size in
  your DEF.
- `./check.sh [file.def]`: full acceptance of a candidate (default
  `solution.def`). Prints the log, a METRICS line (status, error, score,
  core_area, slack/TNS/DRC/connectivity/legality) and STATUS; native Innovus
  reports (placement, timing, DRC) are under the printed REPORTS directory.

## Build your own tools

Write small tools in Python (numpy and mpmath are installed) and keep them in
the workspace: a DEF reader/writer, a netlist graph from `input.def`, a global
placer, a row legaliser with overlap/site/orientation checks, pin assignment,
HPWL and density estimators. A local legality check before every `./check.sh`
saves a lot of time.

## Data

- `env/asap7/techlef_misc/asap7_tech_1x_201209.lef`: the technology LEF the
  evaluator uses (layers, tracks, vias, spacing rules; only the unused Pad
  layer's pitch is patched). `env/asap7/LEF/asap7sc7p5t_28_{R,L,SL}_1x_220121a.lef`:
  cell LEF (site, sizes, pin shapes, OBS). Use the 1x files, not `scaled/`.
- `env/asap7-cells/CELLS.md`, `cells.json`: cell area, pins, function and
  representative SS delays.
- `env/asap7-lib/`: SS Liberty files.

When done, report: the final STATUS, the core size and area, and a short
description of how you placed the design.

The immutable final submission is checked independently. Additional hidden scenarios are reserved for final verification. Do not use network resources, pre-existing EDA solvers or other tasks.
