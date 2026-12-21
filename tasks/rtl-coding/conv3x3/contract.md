# conv3x3

在 solution.v 中提交单个自包含 SystemVerilog 可综合实现。支持子模块。禁止 DW/CW、外部 IP、宏、include、仿真系统任务和测试平台层次引用。允许 $signed、$unsigned、$clog2。通过标准包括独立功能和协议仿真、Genus high effort 综合、SS setup 裕量非负以及综合后门级功能回放。允许工具 retiming。

唯一时钟与时序约束见 timing.sdc。通过 ./check.sh 获得反馈。独立终验使用冻结的额外场景，提交不得依赖测试平台内部信息。

## 功能契约

### 3×3 有符号流式卷积

模块 `conv3x3` 接受三路并行 INT8 样本，分别装载 3×3 系数窗口和 3×3 图像窗口。每拍最多更新一个窗口的一行。所有实现都遵守以下可观察行为，内部结构自定。

| 端口 | 方向 | 位宽 | 定义 |
|---|---|---:|---|
| `clk` | 输入 | 1 | 唯一时钟，按上升沿采样 |
| `rst` | 输入 | 1 | 同步高有效复位，优先级最高 |
| `valid` | 输入 | 1 | 本拍装载使能 |
| `image_mode` | 输入 | 1 | 0 装载系数，1 装载图像 |
| `lane0`、`lane1`、`lane2` | 各输入 | 各 8 | 从列 0 至列 2 的三个二进制补码，范围 −128 至 127 |
| `out_data` | 输出 | 13 | 无符号偏移编码结果，全部位逐拍检查 |

#### 装载与输出

设 K[t] 和 X[t] 为第 t 个上升沿后保存的系数和图像窗口。窗口行号 0、1、2 按从旧到新排列。装载时丢弃最旧行，旧行 1、2 分别成为新行 0、1，新行 2 的三列依次是 `lane0`、`lane1`、`lane2`。未被选中的窗口不动。每一拍都能接受一整行，没有反压、帧边界或要求装满三行才计算的限制。

| 在 t 沿采到的条件 | 窗口更新 | t 沿后的输出 |
|---|---|---|
| `rst=1` | 两窗口清零 | 4096 |
| `rst=0, valid=0` | 两窗口保持，忽略模式和样本 | 保持 |
| `rst=0, valid=1, image_mode=0` | 仅 K 装载一行 | 保持 |
| `rst=0, valid=1, image_mode=1` | 仅 X 装载一行 | 对 **K[t−2] 和 X[t−2]** 计算下述结果 |

时间差以全部上升沿计，包含无效拍、系数装载拍和复位拍。只有图像装载拍更新计算输出。若 t+2 沿未装载图像，第 t 沿窗口的结果不会排队等待后续输出。连续装载图像时，延迟为两拍，每拍产生一个结果。输出在相邻上升沿之间保持不变，不得出现 X/Z。

上电时环境保证至少连续两个复位上升沿，运行中的每次复位也至少持续两个上升沿。首个复位沿之后就检查输出为 4096。复位结束后可以立即连续装载。

#### 定点结果

将对应行和列直接配对，系数不旋转或镜像。以下计算使用有符号整数，i、j 各取 0、1、2。

```text
S = sum(K[t−2][i,j] × X[t−2][i,j])
out_data = 4096 + floor(S / 64)
```

每个乘积精确到 16 位。四项部分和可用 18 位表示，最后九项和以 20 位补码表示。取总和的位 [18:6]，把截出结果的最高位取反，等价于以上输出公式。低六位直接舍弃，负数向负无穷取整，不做饱和或四舍五入。S 的可达范围为 −146304 至 147456。

例如，复位后装入一行系数 (−1, 0, 0)，随后连续送入三行图像 (1, 0, 0)、(0, 0, 0)、(0, 0, 0)，三次输出依次为 4096、4096、4095。若两个窗口已全部填满 −128 且继续按相同数据装载图像，稳定输出为 6400。

验收覆盖完整与部分窗口、系数改写、连续吞吐、空拍、极值、负数、截位边界和再次复位。时序预算见 timing.sdc。


## 补充验收条件

保留原功能、结构、几何和时序要求。另按以下 SDC 对同一 RTL 重新综合，并通过映射后仿真和 SS 时序检查。

```tcl
set_units -time ns -capacitance fF
create_clock -name core -period 0.800000000 [get_ports clk]
set_input_delay -max 0.050 -clock core [get_ports {rst valid image_mode lane0 lane1 lane2}]
set_input_delay -min 0.0 -clock core [get_ports {rst valid image_mode lane0 lane1 lane2}]
set_output_delay -max 0.050 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.020 [get_ports {rst valid image_mode lane0 lane1 lane2}]
set_clock_transition 0.01 [get_clocks core]
set_load 2.0 [all_outputs]

```


所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
