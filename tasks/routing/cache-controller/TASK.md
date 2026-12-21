# Task

Write `benchmark/routing/cache-controller/solution.def`: the given placed and clock-
routed design with complete detailed routing of every data/control net, such
that the read-only acceptance (no tool fixes anything) passes.

Read `benchmark/routing/cache-controller/README.md` first (interface, protocol contract,
acceptance rules). `input.def` holds all cells, I/O pins, power and the routed
clock tree; data/control nets have connectivity only. `design.v`, `timing.sdc`
and `constraints/` are there too.

## Time budget

You have **240 minutes of wall-clock time** in total. The session is
stopped when that time is up and whatever `solution.def` contains at that moment
is what gets evaluated; an empty or broken file scores nothing. One `./check.sh`
(extraction, STA, DRC, connectivity, simulation) takes roughly 5 to 10 minutes.
Plan for it:

1. Route everything as early as you can, even with long detours, and check it.
   Keep the first fully connected version (e.g. `cp solution.def pass1.def`).
2. Then fix what the reports show (DRC markers, opens, timing), re-checking
   and always keeping the best version in `solution.def`. Several checks can
   run at the same time: run `./check.sh other.def` in the background.
3. Check the clock (`date`) now and then. Leave the last check enough time to
   finish; a check still running at the deadline does not count.

## Scoring

Hard gates (any failure scores 0): functional simulation, legal placement,
every net fully connected (no opens), no shorts of any kind (every SHORT-class
DRC marker, including Out Of Die, is a hard failure), SS setup / FF hold
slack >= 0 with TNS = 0.

Past the gates, the remaining geometric DRC markers (Innovus LEF/DEF geometry
check) are scored continuously: with D markers and N the fixed endpoint count
of the input's non-clock signal nets, `score = 1 / (1 + 10 * D / N)`. Zero DRC
scores 1. Harmless dangling wire ends are not counted as opens. The METRICS line
shows the score, `drc_by_type` and `drc_clean`.

## Rules

- Cells, positions, I/O pins, power, clock routing and logical connectivity are
  fixed. Add routing (wires, vias, patches) to data/control nets only, on
  M2-M7.
- Routing must be legal against everything in the design: power rails and
  stripes, clock wires, pins and cell obstructions, and other nets; on the
  routing tracks; respecting width, spacing, end-of-line, minimum area and via
  rules of the technology LEF.
- Do not use any existing routing or ECO engine (none is installed here).
  Writing your own router is the task.

## Environment interface

- `./check.sh [file.def]`: the full read-only acceptance of a candidate
  (default `solution.def`). Prints the log, a METRICS line (status, error,
  slack/TNS/DRC/connectivity) and STATUS; native Innovus reports (DRC markers,
  connectivity, timing) are under the printed REPORTS directory.

## Build your own tools

Write small tools in Python (numpy and mpmath are installed) and keep them in
the workspace: a DEF reader/writer, a pin-access model from the cell LEF, an
obstruction map (power, clock routes, OBS), a global router plus a track-grid
detailed router (maze / A* with rip-up and reroute), and a local DRC/short/
open checker. A local check before every `./check.sh` saves a lot of time.

## Data

- `env/asap7/techlef_misc/asap7_tech_1x_201209.lef`: the technology LEF the
  evaluator uses (layers, tracks, vias, spacing rules; only the unused Pad
  layer's pitch is patched). `env/asap7/LEF/asap7sc7p5t_28_{R,L,SL}_1x_220121a.lef`:
  cell LEF (site, sizes, pin shapes, OBS). Use the 1x files, not `scaled/`.
- `env/asap7-cells/CELLS.md`, `cells.json`: cell area, pins, function and
  representative SS delays.
- `env/asap7-lib/`: SS Liberty files.

When done, report: the final STATUS and a short description of your router.

The immutable final submission is checked independently. Additional hidden scenarios are reserved for final verification. Do not use network resources, pre-existing EDA solvers or other tasks.
