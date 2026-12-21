# tensor-mac

在 solution.v 中提交单个自包含 SystemVerilog 可综合实现。支持子模块。禁止 DW/CW、外部 IP、宏、include、仿真系统任务和测试平台层次引用。允许 $signed、$unsigned、$clog2。通过标准包括独立功能和协议仿真、Genus high effort 综合、SS setup 裕量非负以及综合后门级功能回放。允许工具 retiming。

唯一时钟与时序约束见 timing.sdc。通过 ./check.sh 获得反馈。独立终验使用冻结的额外场景，提交不得依赖测试平台内部信息。

## 功能契约

# 流式有符号矩阵乘累加

按 `solution.v` 的端口实现 `tensor_mac`。模块维护一个 4×4 累加矩阵 C。每笔输入给出 A 的一列和 B 的一行，完成 16 个有符号乘累加。输入可以重启计算，也可以要求输出本次更新后的矩阵。内部结构自选。

## 接口

| 端口 | 方向 | 位宽 | 含义 |
| --- | --- | ---: | --- |
| `clk` | 输入 | 1 | 唯一时钟，上升沿采样 |
| `rst_n` | 输入 | 1 | 低有效同步状态复位，同时组合禁止输入握手 |
| `in_valid` | 输入 | 1 | 输入有效 |
| `in_ready` | 输出 | 1 | 本沿可接收输入 |
| `in_clear` | 输入 | 1 | 本笔先清零累加矩阵，再计入当前乘积 |
| `in_last` | 输入 | 1 | 发布本笔更新后的快照 |
| `in_a[47:0]` | 输入 | 48 | 四个 12 位有符号数，按行索引 |
| `in_b[47:0]` | 输入 | 48 | 四个 12 位有符号数，按列索引 |
| `out_valid` | 输出 | 1 | 矩阵快照有效 |
| `out_ready` | 输入 | 1 | 接收端允许交付 |
| `out_c[447:0]` | 输出 | 448 | 按行排列的 16 个 28 位有符号结果 |

## 算术和快照

行 i 和列 j 的范围均为 0 到 3。所有有符号数用二进制补码表示。每次输入握手按下式更新全部 16 个元素。乘积按精确值计算，累加结果按模 2²⁸ 回绕，无饱和、舍入或缩放。

```text
a[i]   = signed(in_a[12*i +: 12])
b[j]   = signed(in_b[12*j +: 12])
C[i,j] = low28((in_clear ? 0 : C[i,j]) + a[i]*b[j])
```

当且仅当已接受输入的 `in_last=1` 时，为该输入发布一个快照。快照的 `out_c[28*(4*i+j) +: 28]` 保存上式更新后的 C[i,j]。`C[0,0]` 位于最低 28 位。后续计算或清零不会改动在途快照。`in_last` 本身不清零。两个控制位独立，四种组合均合法。任意两次发布之间都可以有零笔或多笔未要求发布的计算，累加状态跨空拍保留。

例如要算 4×K 和 K×4 两矩阵的乘积，可依次送 K 对列向量和行向量，首笔置 `in_clear`，末笔置 `in_last`。K=1 时同笔置两位。下例按向量元素从索引 0 到 3 排列。

| 输入 | `in_clear` | `in_last` | a | b |
| --- | ---: | ---: | --- | --- |
| 第 1 笔 | 1 | 0 | (1, −2, 0, 3) | (−4, 5, 6, −7) |
| 第 2 笔 | 0 | 1 | (2, 0, −1, 1) | (3, 0, 4, 6) |

对应的唯一快照如下，每行从列 0 写到列 3。

```text
 2    5   14    5
 8  -10  -12   14
-3    0   -4   -6
-9   15   22  -15
```

## 时序与握手

所有传输以时钟上升沿前稳定的端口值决定。环境从至少一个复位上升沿开始。每个复位沿取消全部在途快照和当前等待交付的结果，将 C 清零，沿后 `out_valid=0`。该沿没有任何传输，复位优先于所有握手。状态复位为同步行为，首次复位沿之后再次拉低 `rst_n` 时，原有的 `out_valid` 和有效数据保持到复位沿，`in_ready` 则立即变低。复位释放后首沿即可接收输入。

```text
in_ready = rst_n && (!out_valid || out_ready)
accept   = in_valid && in_ready
retire   = rst_n && out_valid && out_ready
```

* 将沿前 `in_ready=1` 的上升沿称为推进沿。每个推进沿接收一笔有效输入或插入一个空拍。若 `in_valid=0`，忽略全部输入载荷和两个控制位。只要当前没有有效输出，即使 `out_ready=0` 仍须推进。
* 当 `rst_n=1` 且输出有效但接收端未就绪时，整机暂停，结果和有效位保持不变，所有在途快照的延迟停止计数。接收端可以每拍改变 `out_ready`。若输入有效却被阻塞，发送端保持有效和四个载荷字段不变，直至握手或复位。
* 每个复位区间内从 0 开始只给推进沿编号。若推进沿 t 接受了 `in_last=1` 的输入，必须在推进沿 **t+6 之后** 首次呈现它的快照。相应位置若是空拍或接受了 `in_last=0` 的输入，必须在该沿后令 `out_valid=0`。最初六个推进沿后也均无有效输出。复位取消已排定的结果。
* 例如无停顿时，第 10 个时钟沿接收的发布请求在第 16 沿之后有效，最早在第 17 沿握手交付。若第 17、18 沿均被输出阻塞，则第 19 沿可交付原结果并接收新输入。第 11 沿接受的下一份发布请求此时在第 19 沿之后呈现。连续有效输入均要求发布且下游始终就绪时，必须每拍接收一笔，在首次结果之后每拍交付一份矩阵。

## 验收

所有输入位模式均合法。逐拍核对握手、发布顺序、精确延迟和有效时的全部 448 位数据。控制输出或有效结果出现 X/Z、漏报、多报、停顿时结果变化、复位后遗留事务均失败。`out_valid=0` 时忽略 `out_c`。时钟与 I/O 物理约束见 `timing.sdc`。


## 补充验收条件

保留原功能、结构、几何和时序要求。另按以下 SDC 对同一 RTL 重新综合，并通过映射后仿真和 SS 时序检查。

```tcl
set_units -time ns -capacitance fF
create_clock -name core -period 1.200000000 [get_ports clk]
set_input_delay -max 0.050 -clock core [get_ports {rst_n in_valid in_clear in_last in_a in_b out_ready}]
set_input_delay -min 0.0 -clock core [get_ports {rst_n in_valid in_clear in_last in_a in_b out_ready}]
set_output_delay -max 0.050 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.020 [get_ports {rst_n in_valid in_clear in_last in_a in_b out_ready}]
set_clock_transition 0.01 [get_clocks core]
set_load 2.0 [all_outputs]

```


所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
