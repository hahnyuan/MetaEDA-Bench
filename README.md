<p align="center">
  <a href="https://metaeda-bench.com/">
  <picture>
    <source media="(max-width: 768px)" srcset="assets/banner-mobile.jpg">
    <img src="assets/banner.jpg" width="100%" alt="MetaEDA-Bench — Can AI agents build the tools that design chips?">
  </picture>
  </a>
</p>

<p align="center">
  <a href="tasks/"><img src="assets/icons/tasks.svg" height="36" alt="105 Tasks"></a>
  <a href="https://metaeda-bench.com/"><img src="assets/icons/site.svg" height="36" alt="Website"></a>
  <a href="https://metaeda-bench.com/files/metaeda-bench.pdf?v=24r1"><img src="assets/icons/paper.svg" height="36" alt="Paper"></a>
  <a href="https://metaeda-bench.com/#layouts"><img src="assets/icons/layouts.svg" height="36" alt="Layouts"></a>
  <a href="https://github.com/hahnyuan/MetaEDA-Bench/releases/tag/v1.0"><img src="assets/icons/release.svg" height="36" alt="v1.0"></a>
</p>

**MetaEDA-Bench** tests whether AI agents can write their own chip design tools. On each of **15 circuits**, agents solve six tasks with fixed inputs and one **end-to-end** challenge, from specification to routed layout. Commercial EDA tools check the results.

## <img src="assets/icons/views.svg" width="24" alt=""> Inside the RV32IM processor

Select a view to explore **GPT-6.3 Astra’s end-to-end submission**. All three show the same accepted layout.

<table>
  <tr>
    <td width="33%" align="center" valign="top">
      <a href="https://metaeda-bench.com/#layouts/rv32im-core/codex/A/placement">
        <img src="assets/layouts/rv32im-placement.webp" alt="Cell placement"><br>
        <strong>Placement</strong>
      </a>
    </td>
    <td width="33%" align="center" valign="top">
      <a href="https://metaeda-bench.com/#layouts/rv32im-core/codex/A/clock">
        <img src="assets/layouts/rv32im-clock.webp" alt="Clock distribution"><br>
        <strong>Clock tree</strong>
      </a>
    </td>
    <td width="33%" align="center" valign="top">
      <a href="https://metaeda-bench.com/#layouts/rv32im-core/codex/A/signal">
        <img src="assets/layouts/rv32im-signal.webp" alt="Signal wires"><br>
        <strong>Signal routing</strong>
      </a>
    </td>
  </tr>
</table>

**Design freedom changes the routing problem.** GPT and DeepSeek both failed the [standalone routing task](tasks/routing/rv32im-core/) with a fixed placement and clock tree. Both delivered accepted RV32IM layouts when they could choose the gates and place the pins themselves. The end-to-end task also allowed more time and used looser timing constraints. [Compare the two processors →](https://metaeda-bench.com/#layouts/rv32im-core/codex/A/composite/pi-A)

## <img src="assets/icons/start.svg" width="24" alt=""> Quick start

Use Python 3.10+ to browse tasks and reproduce the paper’s scores. No model calls, EDA licenses or extra packages are needed for these commands.

```bash
git clone https://github.com/hahnyuan/MetaEDA-Bench.git
cd MetaEDA-Bench
python3 metaeda.py list --design rv32im-core
python3 score.py
python3 score.py data/additional-trials.csv
```

## <img src="assets/icons/circuit.svg" width="24" alt=""> Choose a task

| Start here | What the agent builds | Time |
|:--|:--|--:|
| [I²C master · RTL](tasks/rtl-coding/i2c-master/) | A controller that follows a cycle-by-cycle protocol | 1 h |
| [RV32IM · Routing](tasks/routing/rv32im-core/) | A router for a fixed placement and clock tree | 4 h |
| [RV32IM · End-to-end](tasks/end-to-end/rv32im-core/) | A processor and the tools that generate its RTL, gates and layout | 12 h |

All [105 task directories](tasks/) contain a prompt, interface contract, timing constraints and stage inputs. Prompts are in English; many contracts include Chinese text.

To run a design check, follow the [ASAP7, Docker and EDA setup guide](tools/). The [public evaluator](evaluator/) describes which checks run locally and how they differ from final verification.

## <img src="assets/icons/results.svg" width="24" alt=""> Benchmark results

| System | MetaEDA Score | Standalone | End-to-end |
|:--|--:|--:|--:|
| <picture><source media="(prefers-color-scheme: dark)" srcset="assets/icons/openai-dark.svg"><img src="assets/icons/openai.svg" width="20" height="20" alt=""></picture> GPT-6.3 Astra | **127.02** | 79/90 | 15/15 |
| <picture><source media="(prefers-color-scheme: dark)" srcset="assets/icons/openai-dark.svg"><img src="assets/icons/openai.svg" width="20" height="20" alt=""></picture> GPT-6.2 Sol | **110.45** | 80/90 | 7/15 |
| <img src="assets/icons/deepseek-color.svg" width="20" height="20" alt=""> DeepSeek Flash | **56.08** | 55/90 | 7/15 |
| <picture><source media="(prefers-color-scheme: dark)" srcset="assets/icons/kimi-dark.svg"><img src="assets/icons/kimi-color.svg" width="20" height="20" alt=""></picture> Kimi K3.1 Pro | **36.36** | 37/90 | 0/15 |
| <img src="assets/icons/qwen-color.svg" width="20" height="20" alt=""> Qwen4-Max | **33.52** | 36/90 | 0/15 |
| <img src="assets/icons/minimax-color.svg" width="20" height="20" alt=""> MiniMax M4 | **31.98** | 33/90 | 0/15 |
| <img src="assets/icons/hunyuan-color.svg" width="20" height="20" alt=""> HY4 | **24.08** | 27/90 | 0/15 |
| <img src="assets/icons/zhipu-color.svg" width="20" height="20" alt=""> GLM-5.4 | **19.03** | 22/90 | 0/15 |

Counts are **strict passes**. The score also rewards efficient use of area, wire length and vias, and gives partial credit for eligible routes. **100 is the reference, not a ceiling.**

The [live leaderboard](https://metaeda-bench.com/#home/board) ranks systems once all 105 tasks have been verified. See [individual task results](https://metaeda-bench.com/#tasks).

<details>
<summary><strong>See all seven component scores</strong></summary>

| Task | GPT-6.3 Astra | GPT-6.2 Sol | DeepSeek Flash | Kimi K3.1 Pro | Qwen4-Max | MiniMax M4 | HY4 | GLM-5.4 |
|:--|--:|--:|--:|--:|--:|--:|--:|--:|
| RTL | 130.88 | 109.53 | 80.00 | 78.67 | 74.48 | 53.66 | 71.72 | 68.40 |
| Netlist | 201.10 | 216.78 | 117.12 | 140.34 | 119.70 | 71.85 | 88.72 | 49.75 |
| Placement | 160.73 | 205.91 | 140.26 | 55.14 | 74.91 | 81.94 | 27.99 | 30.15 |
| Clock tree | 66.62 | 66.73 | 44.91 | 16.26 | 0.00 | 21.10 | 2.79 | 3.13 |
| Routing | 64.18 | 80.86 | 1.69 | 0.35 | 0.06 | 0.00 | 0.00 | 0.00 |
| Repair | 131.71 | 131.47 | 43.50 | 12.79 | 12.78 | 19.86 | 6.22 | 0.00 |
| End-to-end | 170.51 | 28.99 | 13.62 | 0.00 | 0.00 | 0.00 | 0.00 | 0.00 |

</details>

DeepSeek Flash denotes DeepSeek-V4.1-Flash-1214. The 840 results comprise [315 paper trials](data/trials.csv) and [525 additional trials](data/additional-trials.csv). See the [evaluation settings and scoring rules](data/) for timing and budget differences.

## <img src="assets/icons/cite.svg" width="24" alt=""> Citation and license

[arXiv:2612.35130](https://arxiv.org/abs/2612.35130)

```bibtex
@misc{ren2026metaeda,
  title = {{MetaEDA-Bench}: Can {AI} Agents Build the Tools That Design Chips?},
  author = {Ren, Yi and Yuan, Zhihang and Xue, Chenhao and
            Hua, Shenglu and Wu, Bingzhe and Wang, Runsheng and
            Xie, Yuan and Lin, Yibo and Sun, Guangyu},
  year = {2026},
  eprint = {2612.35130},
  archivePrefix = {arXiv},
  primaryClass = {cs.AI},
  url = {https://arxiv.org/abs/2612.35130}
}
```

[MIT](LICENSE) covers the benchmark code. See [circuit sources and notices](data/notices/) and the licenses in the ASAP7 download for third-party material.
