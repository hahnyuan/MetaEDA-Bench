<h1 align="center">MetaEDA-Bench</h1>
<p align="center"><strong>Can AI agents build the tools that design chips?</strong></p>
<p align="center">
  <a href="tasks/"><strong>Browse 105 tasks</strong></a> ·
  <a href="tools/">Run a task</a> ·
  <a href="data/">Reproduce scores</a> ·
  <a href="https://metaeda-bench.com/files/metaeda-bench.pdf">Paper</a> ·
  <a href="https://metaeda-bench.com/#layouts">Layout explorer</a>
</p>

**15 circuits. Six independent stages. One end-to-end challenge per circuit.** Agents write their own design tools. The evaluator uses commercial EDA software to test what they produce.

| Start here | What the agent builds | Time |
|:--|:--|--:|
| [I²C master · RTL](tasks/rtl-coding/i2c-master/) | A controller that follows a cycle-by-cycle protocol | 1 h |
| [RV32IM · Routing](tasks/routing/rv32im-core/) | A router for a fixed placement and clock tree | 4 h |
| [RV32IM · End-to-end](tasks/end-to-end/rv32im-core/) | A processor and the tools that generate its RTL, gates and layout | 12 h |

**Why test both scopes?** GPT and DeepSeek both failed to route the fixed RV32IM design. Both delivered accepted layouts when they could choose the gates and move the pins. These tasks also differ in time budget and timing constraints, so the comparison does not isolate the effect of design freedom.

[![Six standalone tasks fix the input to one design stage. The end-to-end task starts from a specification and allows the agent to design the entire flow.](data/overview.png)](tasks/)

## Explore the benchmark

All [105 tasks](tasks/) are in Git. Each directory contains the original prompt, interface contract, timing constraints and stage inputs. The prompts are in English; many contracts include Chinese text. Browse them without installing any software.

```bash
git clone https://github.com/hahnyuan/MetaEDA-Bench.git
cd MetaEDA-Bench
python3 metaeda.py list --design rv32im-core
python3 score.py
```

Python 3.10+ and the standard library are enough to list tasks and recompute scores. To run a design check, follow the [ASAP7, Docker and EDA setup guide](tools/).

## Reference results

| System | Overall | RTL | Netlist | Place | CTS | Route | Repair | End-to-end |
|:--|--:|--:|--:|--:|--:|--:|--:|--:|
| GPT-6.3 Astra | **127.0** | 130.9 | 201.1 | 160.7 | 66.6 | 64.2 | 131.7 | 170.5 |
| DeepSeek-V4.1-Flash-1214 | **56.1** | 80.0 | 117.1 | 140.3 | 44.9 | 1.7 | 43.5 | 13.6 |
| MiniMax M4 | **32.0** | 53.7 | 71.9 | 81.9 | 21.1 | 0.0 | 19.9 | 0.0 |

**100 is the reference, not a ceiling.** The [315 trial records](data/trials.csv) capture both acceptance and measured costs. Only routing allows partial credit. See the [scoring rules and AXI DMA correction](data/) for details.

Local checks use public tests. The [evaluation guide](evaluator/) explains how they differ from the paper’s frozen submissions, hidden tests and independent audits.

## Citation and license

```bibtex
@misc{ren2026metaeda,
  title  = {{MetaEDA-Bench}: Can {AI} Agents Build the Tools That Design Chips?},
  author = {Ren, Yi and Yuan, Zhihang and Xue, Chenhao and Hua, Shenglu and
            Wu, Bingzhe and Xie, Yuan and Lin, Yibo and Sun, Guangyu},
  year   = {2026},
  url    = {https://metaeda-bench.com/}
}
```

[MIT](LICENSE) covers the benchmark code. See [circuit sources and notices](data/notices/) and the licenses in the ASAP7 download for third-party material.
