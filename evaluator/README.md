# Public checks

[Setup](../tools/) · [All tasks](../tasks/) · [Final scoring](../data/)

Run these commands inside an initialized workspace. The original prompts refer to this directory as `/work`. Standalone contracts appear at `benchmark/<stage>/<design>/README.md`. Repair directories carry the original `-natural` suffix. Run checks from the workspace root.

| Workspace | Command | Input |
|:--|:--|:--|
| Standalone | `./check.sh` | The task’s `solution.v` or `solution.def` |
| Standalone | `./check.sh trial.def` | An alternative file in the workspace |
| Placement | `./floorplan.sh 42 42` | Core width and height in µm; writes `floorplan.def` |
| End-to-end | `python3 check.py rtl` | `rtl.v` |
| End-to-end | `python3 check.py cells` | `cells.v` |
| End-to-end | `python3 check.py physical` | `rtl.v`, `cells.v` and `top.def` |

End-to-end commands accept a candidate directory as the last argument. Submit flat gate netlists with named pins and direct connections. The physical checker compares signal endpoints before importing the layout and simulates the gate netlist read back from it. It does not execute `build.py` or prove equivalence. The paper assessed regeneration separately.

## Reading a result

Every check writes to a new `reports/check-…/` directory. Look for `METRICS` in the terminal, `base.log` for standalone runs and `physical.json` for completed layout readback. A nonzero exit means the check failed or could not finish.

**For clock tree synthesis (CTS) and routing, `STATUS=PASS` means the public hard checks passed.** Check `strict_pass` as well. Remaining geometric violations give zero credit for CTS and can earn partial credit for routing. The original prompts describe feedback during search; the [paper’s final score](../data/) also accounts for resource use.

L0 uses the base constraints. L1 and L2 add successively tighter checks to the same submission. For instance, [I²C RTL](../tasks/rtl-coding/i2c-master/) starts at 1 ns and also has to meet a 0.8 ns clock at L2 with tighter I/O conditions. The exact requirements are in each contract. End-to-end tasks use base timing.

## Scope of reproduction

The [launcher](../tools/docker.py) mounts fixed inputs, [public testbenches and conditions](checks/), [evaluation code](eval/) and any [task-specific overrides](profiles/) read-only. The [public entry point](public/evaluate.py) dispatches the check. Only the evaluator may use EDA engines. Agents must implement their own tools, without network access, reference solutions or other tasks.

This is a local development workflow. It records deadlines without enforcing them and exposes full local reports. In the study, agents received filtered feedback and ran in isolation. Ten circuits were graded at levels selected after submission; five had their levels disclosed in advance. This release discloses all levels.

Hidden tests, deadline enforcement, the final geometry audit and the measurement of all scoring costs remain separate from public checks. A local pass alone cannot establish an official benchmark score.
