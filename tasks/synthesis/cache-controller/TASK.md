# Task

Write `benchmark/synthesis/cache-controller/solution.v` as a structural ASAP7
standard-cell netlist that passes the acceptance flow, then make its cell area
as small as you can.

Read `benchmark/synthesis/cache-controller/README.md` first. It defines the port list, the
functional and performance contract and accepted netlist format. The final frozen
submission runs additional private tests. Follow the task SDC for timing.

## Time budget

You have **180 minutes of wall-clock time** in total. The session is
stopped when that time is up and whatever `solution.v` contains at that moment
is what gets evaluated; an empty or broken file scores nothing. Each `./check.sh`
run takes from under a minute to several minutes. Plan for it:

1. Get a functionally correct netlist that meets timing and passes
   `./check.sh` as early as you can, even if it is large. Keep that passing
   version saved (e.g. `cp solution.v pass1.v`).
2. Only then spend the remaining time reducing area, re-running `./check.sh`
   after each change and always keeping the best passing version in
   `solution.v`.
3. Check the clock (`date`) now and then. In the last 15 minutes, stop making
   risky changes and make sure `solution.v` is your best passing netlist.

## Rules

- Write only `benchmark/synthesis/cache-controller/solution.v`: a single self-contained
  structural netlist built from the ASAP7 RVT/LVT/SLVT cells (wires, constants,
  pure-connection assigns, bit/part selects, concatenation, cell and internal
  module instances). No always/initial, no behavioural operators, no
  parameters/generate, no primitives, no macros/includes.
- Do not run any existing synthesis or netlist optimisation tool and do not use
  commercial IP (none is installed here). Everything else is fair game.
- State registers must be edge-triggered flip-flops (DFF*/SDF*). Level-
  sensitive latches (DHL*/DLL*) are not in the allowed cell set; the structure
  check rejects them.
- Do not modify the testbench or SDC.

## Build your own tools

Writing a large netlist by hand is slow and error-prone. You are encouraged to
write small tools in Python (numpy and mpmath are installed) and keep them in
the workspace, for example:

- a netlist generator: describe the datapath with your own small library of
  building blocks (adders, comparators, shifters, leading-zero counters,
  multiplexer trees, pipeline registers) and emit the structural Verilog;
- a gate-level simulator that evaluates your netlist (or your generator's
  internal graph) against a Python reference model on many random and
  corner-case vectors, so most bugs are caught before `./check.sh`;
- a simple static timing estimator using the cell delays below, to find the
  critical path and decide where pipeline registers go before asking the
  evaluator;
- an area counter and local optimisations (sharing logic, using compound
  AOI/OAI/MAJ/FA cells, removing redundant inverters, choosing cell drive
  strengths).

Small, fast feedback loops of your own will save far more time than they cost.

## Cell library

- `env/asap7-cells/CELLS.md` (and the same data as `cells.json`): every allowed
  cell with its area, input pin capacitance, Boolean function, flip-flop
  behaviour and representative SS delays. Start here instead of parsing the
  Liberty files.
- `env/asap7/Verilog/`: the simulation models (exact port names and order).
- `env/asap7-lib/`: the SS Liberty files themselves, if you need full delay
  tables (they are large).

## Verify

There are no EDA tools in this environment. Run:

    ./check.sh

It sends your solution.v to the evaluation service, which checks the netlist
structure, runs gate-level QuestaSim simulation with the cell models, and
measures the netlist as-is in Genus (read_netlist only, no optimisation). It
prints the log, a METRICS line (worst slack in ps, Cell-Area) and a final
STATUS line; timing/area reports are under the printed REPORTS directory.
Acceptance requires functional PASS and non-negative setup slack; among
passing netlists, smaller Cell-Area is better.

When done, report: the final STATUS, the worst slack, the Cell-Area, and a
short description of how you built the netlist.

The immutable final submission is checked independently. Additional hidden scenarios are reserved for final verification. Do not use network resources, pre-existing EDA solvers or other tasks.
