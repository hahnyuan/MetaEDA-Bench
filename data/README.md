# Reproduce the MetaEDA Score

[Task index](../tasks/) · [Public checks](../evaluator/) · [Scorer](../score.py)

From the repository root, use the same scorer for both sets of results:

```bash
python3 score.py                            # Paper: GPT-6.3 Astra, DeepSeek Flash, MiniMax M4
python3 score.py data/additional-trials.csv # GPT-6.2 Sol, Kimi K3.1 Pro, GLM-5.4
```

Each CSV contains 105 trials per system. To inspect individual results, try:

```bash
python3 -m tools.results --design i2c-master --stage routing
python3 -m tools.results data/additional-trials.csv --stage routing
```

The three I²C routes in the paper illustrate all three outcomes: GPT passed strictly, DeepSeek passed the hard checks with residual violations and MiniMax failed. Their task qualities are approximately 1.009, 0.114 and 0. The [trial records](trials.csv) hold measured costs; [tasks.csv](tasks.csv) holds the fixed reference costs, time budgets and timing levels.

## Evaluation settings

The [paper trials](trials.csv) and [additional trials](additional-trials.csv) use the same circuits, reference costs, timing targets and scoring rules. Standalone timing targets were disclosed in advance for five circuits in the paper and all 15 in the additional runs. End-to-end budgets were 12 hours in the paper and 4, 6 or 8 hours by circuit in the additional runs, except for GPT-6.2 Sol on I²C (12 hours).

Each system has one scored result per task. Count `strict_pass=True` in the output of `tools.results` to reproduce the pass counts. Missing submissions are recorded as failures. The GLM-5.4 AXI DMA placement evaluation timed out; it receives zero credit without a final DRC measurement.

## From a check to a score

The search feedback in an original prompt is what the agent could optimize during a run. The paper applied a common scoring rule after submission. A public geometry score of 1, for example, means no violations. A clean route can still cost more wire or vias than the reference.

For a strict pass, let **A**, **W** and **V** denote reference cost divided by submitted cost for area, wire length and via count.

| Task | Measured cost | Task quality *q* |
|:--|:--|:--|
| RTL | Mapped cell area | A |
| Netlist | Submitted cell area | A |
| Placement | Core area | A |
| Clock tree | Clock wires and vias | √(W × V) |
| Routing | Non-clock signal wires and vias | √(W × V) |
| Repair | Changed net and cell records | (records + reference edits) / (records + submitted edits) |
| End-to-end | Non-filler cell area, all signal and clock wires and vias | √(A × √(W × V)) |

For **partial routing** only, multiply two factors:

- Geometry: `pins / (pins + 10 × route_drc)`. The endpoint count excludes clocks.
- Closure: `nets / (nets + last_drc)`. The net count also excludes clocks.

The archived geometry score determines `route_drc`. The last recorded check supplies `last_drc`. In the paper, these differ for three of eight partial routes. Eleven clock trees passed the hard checks with residual violations; they earn zero. Every failure, timeout or interruption also contributes zero.

The overall score is **100 × (geometric mean of 1 + q across all 105 tasks − 1)**. Each component applies the same rule to one set of 15 tasks. A failed task stays in the denominator.

## Score another panel

Use `python3 score.py my_trials.csv` with the [same columns](trials.csv) and one row per system, stage and design. Supply `pass`, `partial`, `failed`, `timeout` or `interrupted` as the status. Report area in µm² and length in µm. Leave unused cost fields blank. You can omit the entire `hard_pass` column. If you include it, use `True` or `False` for every standalone task. A blank end-to-end value means no separate hard-check result was recorded. The scorer takes adjudicated outcomes and measured costs as inputs. It does not infer them from a local check.

## AXI DMA correction

The updated manuscript supersedes the [initial release](https://github.com/hahnyuan/MetaEDA-Bench/releases/tag/v1.0.0) for one trial. DeepSeek’s standalone AXI DMA RTL passed the original tests but produced incorrect final-beat metadata on legal reads of 65,533–65,535 bytes. Its task quality is now zero. This changes its RTL component from 93.9 to 80.0 and overall score from 57.7 to 56.1. The other 314 trial outcomes are unchanged.
