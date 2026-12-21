# Task

Write `benchmark/drv-fixing/cache-controller-natural/solution.def`: the given placed and fully
routed design with its geometric DRC violations (and any timing violations)
repaired, such that the read-only acceptance (no tool fixes anything) passes.

Read `benchmark/drv-fixing/cache-controller-natural/README.md` first (interface, protocol
contract, acceptance rules). `input.def` is a complete design: all cells, I/O
pins, power, the routed clock tree and the detailed routing of every data/control
net. Logical simulation and the connectivity report pass. Physical DRC can include
shorts between distinct nets. Repair data-side geometry even if a short touches
a frozen clock or power net. The input has geometric DRC
violations and may miss timing. `input-validation.json` holds the evaluator's
metrics of `input.def` itself (DRC count, slack). `design.v`, `timing.sdc` and
`constraints/` are there too.

## Time budget

You have **240 minutes of wall-clock time** in total. The session is
stopped when that time is up and whatever `solution.def` contains at that moment
is what gets evaluated; an empty or broken file scores nothing. One `./check.sh`
(extraction, STA, DRC, connectivity, simulation) takes roughly 5 to 10 minutes.
Plan for it:

1. Start by checking `input.def` itself (`./check.sh benchmark/drv-fixing/cache-controller-natural/input.def`)
   to get the DRC marker report, then copy it to `solution.def` so there is
   always a fully connected file in place.
2. Fix the reported violations locally, re-check, and always keep the best
   version in `solution.def`. Never trade connectivity for DRC: an open net
   fails as surely as a DRC marker. Several checks can run at the same time:
   run `./check.sh other.def` in the background.
3. Check the clock (`date`) now and then. Leave the last check enough time to
   finish; a check still running at the deadline does not count.

## Scoring

Pass (1) or fail (0): functional simulation, legal placement, every net fully
connected (no opens, no shorts), SS setup / FF hold slack >= 0 with TNS = 0,
geometric DRC = 0 (Innovus LEF/DEF geometry check).

## Rules

- Core, rows, tracks, I/O pins, power, the clock tree (clock cells, DFFs and
  clock wiring) are fixed.
- Allowed ECOs: move combinational cells (legally: on a row site, legal
  orientation, no overlap); swap a cell for another drive strength / VT of the
  same function family; insert or remove non-inverting buffers (BUF/HB1/HB2/HB3/HB4) on data
  nets; reroute data/control nets on M2-M7.
- No logic restructuring: after contracting buffers, every original instance
  keeps its function family and its pin connectivity.
- Routing must be legal against everything in the design: power rails and
  stripes, clock wires, pins and cell obstructions, and other nets; on the
  routing tracks; respecting width, spacing, end-of-line, minimum area and via
  rules of the technology LEF.
- Do not use any existing placement, routing or ECO engine (none is installed
  here). Writing your own repair tools is the task.

## Environment interface

- `./check.sh [file.def]`: the full read-only acceptance of a candidate
  (default `solution.def`). Prints the log, a METRICS line (status, error,
  slack/TNS/DRC/connectivity) and STATUS; native Innovus reports (DRC markers,
  connectivity, timing) are under the printed REPORTS directory.

## Build your own tools

Write small tools in Python (numpy and mpmath are installed) and keep them in
the workspace: a DEF reader/writer that round-trips the input unchanged, a
parser for the DRC marker report, an obstruction map (power, clock routes,
pins, OBS), a local rip-up-and-reroute for the nets around each marker, and a
local DRC/short/open checker. A local check before every `./check.sh` saves a
lot of time.

## Data

- `env/asap7/techlef_misc/asap7_tech_1x_201209.lef`: the technology LEF the
  evaluator uses (layers, tracks, vias, spacing rules; only the unused Pad
  layer's pitch is patched). `env/asap7/LEF/asap7sc7p5t_28_{R,L,SL}_1x_220121a.lef`:
  cell LEF (site, sizes, pin shapes, OBS). Use the 1x files, not `scaled/`.
- `env/asap7-cells/CELLS.md`, `cells.json`: cell area, pins, function and
  representative SS delays.
- `env/asap7-lib/`: SS Liberty files.

When done, report: the final STATUS, the violations you found and how you fixed
them.

The immutable final submission is checked independently. Additional hidden scenarios are reserved for final verification. Do not use network resources, pre-existing EDA solvers or other tasks.
