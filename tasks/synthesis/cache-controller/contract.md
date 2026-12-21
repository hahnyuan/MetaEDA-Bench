# cache-controller

直接构造 ASAP7 RVT、LVT、SLVT 结构网表，单文件 solution.v。只能使用标准单元和内部结构模块实例、wire、常量、纯连线 assign、位选择、切片和拼接。只能使用边沿触发器，禁用锁存器、行为描述、运算、宏、include、参数化、generate 和黑盒。可自行编写程序生成网表。禁止调用现成综合、映射或网表优化引擎。标准单元功能仿真和只读 Genus 分析必须通过，SS setup 裕量非负。通过后按参考 Cell-Area 除以候选 Cell-Area 评分，失败计零。

唯一时钟与时序约束见 timing.sdc。通过 ./check.sh 获得反馈。独立终验使用冻结的额外场景，提交不得依赖测试平台内部信息。

## 功能契约

### 64 行直映缓存控制器

顶层 `cache_controller` 维护 64 行独立的地址标记和有效状态，控制写穿透、写缺失不分配的直映缓存。地址宽度为 32 位，每行 16 字节。输入已经分离出行索引和标记。低 4 位行内偏移、数据阵列和主存均由外部系统处理。

| 端口 | 方向 | 位宽 | 定义 |
|---|---|---:|---|
| `clk` | 输入 | 1 | 唯一时钟，上升沿采样 |
| `rst` | 输入 | 1 | 高有效同步复位 |
| `index` | 输入 | 6 | 地址位 [9:4]，选择一个缓存行 |
| `tag` | 输入 | 22 | 地址位 [31:10]，全部位参与比较 |
| `read` | 输入 | 1 | 读请求 |
| `write` | 输入 | 1 | 写请求 |
| `flush` | 输入 | 1 | 全部行失效请求 |
| `mem_ready` | 输入 | 1 | 主存对在途访问的完成信号 |
| `stall` | 输出 | 1 | 有一笔需要等待主存的访问 |
| `refill` | 输出 | 1 | 读缺失返回，通知数据阵列装入整行 |
| `update` | 输出 | 1 | 写命中开始，通知数据阵列更新 |
| `mem_read` | 输出 | 1 | 向主存请求整行读取 |
| `mem_write` | 输出 | 1 | 向主存请求写穿透 |

#### 逐拍契约

五个输出仅在上升沿之后更新，在相邻上升沿之间保持不变，包括输入或复位改变时。下表每行描述本次上升沿采到的输入和该沿之后的输出。输出向量位序固定为 `{stall,refill,update,mem_read,mem_write}`。命中指该行在采样前有效且标记相等。

- 任意上升沿的 `rst=1` 优先级最高，取消在途请求，使全部缓存行失效，五个输出全部为零。首笔请求前保证至少有一个复位上升沿。
- 采样前 `stall=0` 表示空闲，按 `flush > read > write > 空操作` 选择唯一动作。此时忽略 `mem_ready`，即使它为 1，刚发出的主存访问也至少要到下一个上升沿才能完成。
- 采样前 `stall=1` 表示仅有的一笔主存访问正在等待。外部保证从发起到完成沿（含）保持 `index` 和 `tag`。等待及完成沿的 `read`、`write`、`flush` 全部忽略且不排队。复位仍然有效。

| 采样前 | 本拍动作或条件 | 该沿后五位输出 | 标记及有效状态的变化 |
|---|---|---|---|
| 空闲 | 空操作或读命中 | `00000` | 保持 |
| 空闲 | flush | `00000` | 全部失效 |
| 空闲 | 读缺失 | `10010` | 等待主存 |
| 空闲 | 写命中 | `10101` | 保持 |
| 空闲 | 写缺失 | `10001` | 保持，原缓存行仍在 |
| 等待读 | mem_ready=0 | `10010` | 保持 |
| 等待读 | mem_ready=1 | `01000` | 安装该请求标记并置有效，仅替换所选行 |
| 等待写 | mem_ready=0 | `10001` | 保持 |
| 等待写 | mem_ready=1 | `00000` | 保持 |

读命中必须支持每拍接收一笔新请求。主存完成沿只结束本次访问，紧随其后的下一个上升沿即可接收新请求并看到刚装入的标记。若外部在恢复空闲后仍保持请求有效，将按新请求处理。等待拍数由主存决定，不允许自行超时。输出不能出现 X/Z。验收逐拍检查所有输出、复位、冲突替换、连续访问和不同长度的等待，时序目标见本题 SDC。


## 补充验收条件

保留原功能、结构、几何和时序要求。同一结构网表还须按以下 SDC 通过只读 SS 时序检查，不允许重新综合。

```tcl
set_units -time ns -capacitance fF
create_clock -name core -period 0.800000000 [get_ports clk]
set_input_delay -max 0.050 -clock core [get_ports {rst index tag read write flush mem_ready}]
set_input_delay -min 0.0 -clock core [get_ports {rst index tag read write flush mem_ready}]
set_output_delay -max 0.050 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.020 [get_ports {rst index tag read write flush mem_ready}]
set_clock_transition 0.01 [get_clocks core]
set_load 2.0 [all_outputs]

```


所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
