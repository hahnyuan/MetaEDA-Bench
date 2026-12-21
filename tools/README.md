# Run a task

[Task index](../tasks/) · [Evaluator](../evaluator/) · [Scoring](../data/)

Use Python 3.10+ from the repository root. The [task files](../tasks/) are already in Git. The separate download supplies the pinned [ASAP7 library](https://github.com/The-OpenROAD-Project/asap7sc7p5t_28/tree/e5bd25da72cd297b8c0ec6f77600e0cbaa1124d0), cell catalog and Liberty cache.

## 1. Install the library once

Download [metaeda-asap7.tar.gz](https://github.com/hahnyuan/MetaEDA-Bench/releases/download/v1.1.0/metaeda-asap7.tar.gz) while signed in to GitHub. Pass its path to the installer. If the asset is publicly accessible, omit the path to download it automatically. An existing v1.0.0 installation in `.metaeda/` also works.

```bash
python3 metaeda.py fetch ~/Downloads/metaeda-asap7.tar.gz
python3 -m unittest
```

The installer verifies the archive before unpacking it. The tests exercise all 105 workspaces without calling EDA tools.

## 2. Prepare the evaluator

Public checks require Docker on Linux and your own licensed x86-64 image. It must accept `python3` commands under the host UID and GID, with Python 3.10+ and the following executables on its `PATH`. Use the listed versions: the evaluator checks Cadence builds against the frozen reference environment.

| Software | Invocation | Role |
|:--|:--|:--|
| Siemens QuestaSim 2024.2 | `vlib`, `vlog -sv`, `vsim -c` | Functional simulation of RTL, gates and layout readback |
| Cadence Genus 23.14-s090_1 | `genus -no_gui -batch -files …` | RTL synthesis and analysis of submitted gates without remapping |
| Cadence Innovus 23.14-s088_1 | `innovus -no_gui -batch -abort_on_error -files …` | Physical implementation, extraction, connectivity, timing and design rule checks |

Set the license variables your installation requires. The launcher forwards `CDS_LIC_FILE`, `MGLS_LICENSE_FILE` and `SALT_LICENSE_SERVER` when set. The diagnostic checks executable discovery only; it does not verify versions or check out licenses.

```bash
export METAEDA_IMAGE=your-licensed-eda-image
python3 -m tools.doctor
```

## 3. Start one workspace

For example, choose [I²C RTL](../tasks/rtl-coding/i2c-master/). Initialization records the deadline immediately. Read `TASK.md`, then the contract in `benchmark/rtl-coding/i2c-master/README.md`. Write the controller in `solution.v` in that directory.

```bash
python3 metaeda.py init rtl-coding i2c-master runs/i2c
cd runs/i2c
# After implementing the controller:
./check.sh
```

Each [task page](../tasks/) has a ready-to-copy command. The [public check guide](../evaluator/) covers alternative files, floorplans and end-to-end submissions.
