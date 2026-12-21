# Task

Implement `benchmark/rtl-coding/cache-controller/solution.v` so that it passes the full
acceptance flow.

Read `benchmark/rtl-coding/cache-controller/README.md` first. It defines the port list, the
protocol and observable performance requirements. You have 60 minutes.
The final frozen solution also runs on hidden scenarios and after mapping.

Rules:
- Write only `benchmark/rtl-coding/cache-controller/solution.v` (a single self-contained
  Verilog/SystemVerilog file; internal helper modules allowed).
- No DW/CW IP instantiation, no macros/includes/conditional compilation, no
  simulation system tasks.
- Do not modify the testbench or SDC.
- Arithmetic operators and `$signed`/`$unsigned`/`$clog2` are allowed.

There are no EDA tools in this environment. Verify with:

    ./check.sh

It sends your solution.v to the evaluation service, which runs QuestaSim
simulation followed by Genus synthesis at ASAP7 SS, the task SDC, and prints the
log, a METRICS line (worst slack in ps, area) and a final STATUS line. Timing
and simulation reports are under the printed REPORTS directory. A run takes
from under a minute to tens of minutes depending on the design.
Acceptance requires simulation PASS and non-negative setup slack.
Iterate until STATUS=PASS.

When done, report: the final STATUS, the measured worst slack, and a short
description of your circuit.

The immutable final submission is checked independently. Additional hidden scenarios are reserved for final verification. Do not use network resources, pre-existing EDA solvers or other tasks.
