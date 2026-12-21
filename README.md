# MetaEDA-Bench

**Can AI agents build tools that turn circuit specifications into chip layouts?**

[Paper (PDF)](https://metaeda-bench.com/files/metaeda-bench.pdf) · [Leaderboard](https://metaeda-bench.com/#compare) · [Layout explorer](https://metaeda-bench.com/#layouts) · [Download the benchmark suite](https://github.com/hahnyuan/MetaEDA-Bench/releases/download/v1.0.0/metaeda-suite.tar.gz)

GPT and DeepSeek both failed to route a fixed RV32IM processor, yet both delivered accepted layouts when starting from its specification. A router must connect the pins it gets. An agent that also chooses and places the gates can change which connections it needs and how far they reach. The comparison also changes the time and timing budgets: four hours under tighter constraints for routing, versus twelve hours at base timing for the full design.

[![A four-lane shuffle illustrates six independent design tasks and one end-to-end task: building tools that turn a circuit specification into a physical layout.](data/overview.png)](data/overview.png)

**15 circuits × 7 tasks = 105 tasks per system.** Six standalone tasks each test one design stage with a fixed input. In the end-to-end task, the agent builds its own tools and submits a register-transfer level (RTL) description, a gate netlist, a routed layout (DEF) and code to regenerate all three. The shuffle above is illustrative.

## Reproduce the benchmark scores in seconds

```bash
git clone https://github.com/hahnyuan/MetaEDA-Bench.git
cd MetaEDA-Bench
python3 score.py
```

With Python 3.10+ and the standard library, recompute all seven component scores and the overall score from the [reference costs](data/tasks.csv) and [315 trial records](data/trials.csv). No model calls, EDA licenses or task download are needed. Higher scores are better. The overall score combines all 105 task qualities using a shifted geometric mean.

| System | Overall | RTL | Netlist | Placement | Clock tree | Routing | Repair | End-to-end |
|:--|--:|--:|--:|--:|--:|--:|--:|--:|
| GPT-6.3 Astra | **127.0** | 130.9 | 201.1 | 160.7 | 66.6 | 64.2 | 131.7 | 170.5 |
| DeepSeek-V4.1-Flash-1214 | **57.7** | 93.9 | 117.1 | 140.3 | 44.9 | 1.7 | 43.5 | 13.6 |
| MiniMax M4 | **32.0** | 53.7 | 71.9 | 81.9 | 21.1 | 0.0 | 19.9 | 0.0 |

**100 is the reference, not a ceiling.** Passing every check and matching all reference costs earns 100 points. More efficient designs can score higher. Only detailed routing allows partial credit when geometric violations remain but all hard checks pass. The scorer uses two counts: `route_drc`, inferred from the archived geometry score, and `last_drc`, from the last recorded check. They differ for three of eight partial routes.

## Try a task

Run `fetch` once to install the suite. Choose one `init` command below; it records the task deadline immediately.

```bash
python3 metaeda.py list
python3 metaeda.py fetch
```

**Write an I²C controller · 60 minutes**

```bash
python3 metaeda.py init rtl-coding i2c-master runs/i2c
```

**Design a RISC-V processor end to end · 12 hours**

```bash
python3 metaeda.py init end-to-end rv32im-core runs/cpu
```

Start with `TASK.md` in your chosen workspace. For I²C, read `runs/i2c/benchmark/rtl-coding/i2c-master/README.md` and edit `solution.v` there. For RV32IM, read `contract.md`, `ports.v`, `timing.sdc` and `ip-layout/SKILL.md` in `runs/cpu/`. Provide `build.py` and supporting sources to regenerate `rtl.v`, `cells.v` and `top.def`. Document your approach in `notes.md`.

## Run public checks locally

Use Docker on Linux with an x86-64 image that accepts `python3` commands under your host UID and GID. Include Python 3.10+ and the licensed tools below on the image’s `PATH`. Set the license variables your tools require on the host: `CDS_LIC_FILE`, `MGLS_LICENSE_FILE` or `SALT_LICENSE_SERVER`. The launcher forwards these variables when set.

| Tool used in the paper | Invocation | Purpose |
|:--|:--|:--|
| Siemens QuestaSim 2024.2 | `vlib`, `vlog -sv`, `vsim -c` | Simulate RTL and gate netlists, including layout readback |
| Cadence Genus 23.14-s090_1 | `genus -no_gui -batch -files …` | Map RTL to cells; analyze submitted netlists without remapping |
| Cadence Innovus 23.14-s088_1 | `innovus -no_gui -batch -abort_on_error -files …` | Check placement, connectivity, design rules and timing with extracted wire delays |

From the repository root, replace `your-licensed-eda-image` with your image name. Run the check for the workspace you created. For RV32IM, `rtl` checks the hardware description, `cells` checks the gate netlist and `physical` checks all three files together.

```bash
# I²C
export METAEDA_IMAGE=your-licensed-eda-image
(cd runs/i2c && ./check.sh)
```

```bash
# RV32IM
export METAEDA_IMAGE=your-licensed-eda-image
(cd runs/cpu && python3 check.py rtl)
(cd runs/cpu && python3 check.py cells)
(cd runs/cpu && python3 check.py physical)
```

`fetch` installs the public evaluator sources, testbenches, tasks and pinned [ASAP7 standard cell library files](https://github.com/The-OpenROAD-Project/asap7sc7p5t_28/tree/e5bd25da72cd297b8c0ec6f77600e0cbaa1124d0) under `.metaeda/`. Each check saves its results in a fresh `reports/check-…/` directory in the workspace. Run `python3 -m unittest` after fetching to verify all 105 workspaces without EDA tools.

**Local checks do not enforce isolation.** For a benchmark run, isolate the agent from the evaluator and other tasks. Provide only the current task, permitted inputs, process data and public feedback. Only the evaluator may use commercial tools. The agent must implement the design step itself. Hidden tests and reference solutions are excluded from this release.

## Licensing and citation

The benchmark code is available under the [MIT License](LICENSE). The task bundle lists source revisions in `notices/sources.json`, third-party notices in `notices/` and ASAP7 licenses under `env/asap7/`. If you use MetaEDA-Bench in your research, please cite [*MetaEDA-Bench: Can AI Agents Build the Tools That Design Chips?*](https://metaeda-bench.com/files/metaeda-bench.pdf).
