# Task

Write `benchmark/cts/cache-controller/solution.def`: the given placed design plus a
complete clock tree you build yourself (clock buffers/inverters placed legally)
and complete detailed routing of every clock net, such that the fixed
downstream flow (data routing and postRoute optimisation, no CTS) closes timing
with zero DRC.

Read `benchmark/cts/cache-controller/README.md` first (interface, protocol contract,
acceptance rules). `input.def` is the converged design with the clock tree, all
signal routing and filler removed: every register's CLK pin is connected
directly to `clk`. `design.v`, `timing.sdc` and `constraints/` are there too.

## Time budget

You have **240 minutes of wall-clock time** in total. The session is
stopped when that time is up and whatever `solution.def` contains at that moment
is what gets evaluated; an empty or broken file scores nothing. One `./check.sh`
runs the entry checks, clock latency, data routing and optimisation and takes
roughly 5 to 30 minutes depending on design size. Plan for it:

1. Aim first for any tree that passes the entry checks: every clock branch
   routed, no clock DRC, clock transitions within the library limits. A
   correct, simple tree that passes beats an elaborate one that does not.
   Keep the first passing version (e.g. `cp solution.def pass1.def`).
2. Several checks can run at the same time: run `./check.sh other.def` in the
   background for parallel experiments.
3. Check the clock (`date`) now and then. Leave the last check enough time to
   finish; a check still running at the deadline does not count.

## Scoring

Hard gates (any failure scores 0): entry checks (legal placement, clock
connectivity from `clk` to every register CLK pin with original polarity,
single driver per net, all clock branches routed, no opens or shorts, SS/FF
clock transition within the library limits), then after the downstream flow:
functional simulation, connectivity, no shorts, SS setup / FF hold slack >= 0
with TNS = 0, clock transition still within the library limits.

Past the gates, geometric DRC is scored continuously per stage:
`S = 1 / (1 + 10 * D / N)` with D the stage's DRC markers; N is the register
clock-pin count for the entry stage and the endpoint count of all input signal
nets for the final stage. The score is `sqrt(S_entry * S_final)`; zero DRC at
both stages scores 1. The METRICS line shows the score and `drc_clean`.

## Rules

- All existing components (data cells, registers, data buffers) keep their
  type, position, orientation and connections; core, I/O pins and power are
  fixed.
- You may only add clock BUF/HB/INV cells from the PDK, the clock nets that
  connect them, and the routing of clock nets (M2-M7). No signal (data) wiring,
  no logic changes, no gated or generated clocks; every register keeps its
  clock polarity (an even number of inversions).
- New cells must be placed legally: on a row site, legal orientation, no
  overlap with existing cells, inside the core.
- Routing must be legal geometry against everything already in the design
  (power stripes and rails, pins, cell obstructions), on the routing tracks,
  respecting width/spacing/via rules of the technology LEF.
- Do not use any existing CTS, placement, routing or ECO engine (none is
  installed here). Writing your own tree builder, legaliser and clock router
  is the task.

## Environment interface

- `./check.sh [file.def]`: full acceptance of a candidate (default
  `solution.def`). Prints the log, a METRICS line (status, error, score, entry
  checks, slack/TNS/DRC/connectivity, clock transition) and STATUS; native
  Innovus reports (clock-entry DRC and connectivity, timing, transitions) are
  under the printed REPORTS directory.

## Build your own tools

Write small tools in Python (numpy and mpmath are installed) and keep them in
the workspace: a DEF reader/writer, an obstruction map from LEF + DEF (cell
OBS, pins, power stripes and vias), a tree builder (e.g. H-tree / clustering /
DME with buffer insertion), a legaliser for new cells, a grid maze router on
the track grid with via stacks, and a local DRC/short checker. A local
geometry check before every `./check.sh` saves a lot of time.

## Data

- `env/asap7/techlef_misc/asap7_tech_1x_201209.lef`: the technology LEF the
  evaluator uses (layers, tracks, vias, spacing rules; only the unused Pad
  layer's pitch is patched). `env/asap7/LEF/asap7sc7p5t_28_{R,L,SL}_1x_220121a.lef`:
  cell LEF (site, sizes, pin shapes, OBS). Use the 1x files, not `scaled/`.
- `env/asap7-cells/CELLS.md`, `cells.json`: cell area, pins, function and
  representative SS delays.
- `env/asap7-lib/`: SS Liberty files (max_transition, delay tables).

When done, report: the final STATUS, a description of your tree (levels,
buffers) and router.

The immutable final submission is checked independently. Additional hidden scenarios are reserved for final verification. Do not use network resources, pre-existing EDA solvers or other tasks.
