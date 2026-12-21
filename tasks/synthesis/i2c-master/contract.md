# i2c-master

直接构造 ASAP7 RVT、LVT、SLVT 结构网表，单文件 solution.v。只能使用标准单元和内部结构模块实例、wire、常量、纯连线 assign、位选择、切片和拼接。只能使用边沿触发器，禁用锁存器、行为描述、运算、宏、include、参数化、generate 和黑盒。可自行编写程序生成网表。禁止调用现成综合、映射或网表优化引擎。标准单元功能仿真和只读 Genus 分析必须通过，SS setup 裕量非负。通过后按参考 Cell-Area 除以候选 Cell-Area 评分，失败计零。

唯一时钟与时序约束见 timing.sdc。通过 ./check.sh 获得反馈。独立终验使用冻结的额外场景，提交不得依赖测试平台内部信息。

## 功能契约

### I²C 主控制器

实现顶层 `i2c_master`。主机用命令、写数据和读数据三个握手通道控制一条 7 位地址、8 位字节的开漏总线。每条命令只操作一个地址和方向。内部结构自定，本题以数字端口上逐拍可观察的行为验收。

#### 端口

表中的位宽按端口顺序列出，多位总线均为 `[位宽-1:0]`。所有输入仅在 `clk` 上升沿采样，所有有效输出在该沿后更新并保持至下一沿。

| 端口 | 方向 | 位宽 | 作用 |
|---|---|---|---|
| `clk`、`rst` | 输入 | 1、1 | 唯一时钟、同步高有效复位 |
| `prescale`、`stop_on_idle` | 输入 | 16、1 | 无符号时基 P、保持总线时自动停止使能 |
| `s_axis_cmd_address` | 输入 | 7 | 不含读写位的从机地址 |
| `s_axis_cmd_start`、`s_axis_cmd_stop` | 输入 | 1、1 | 强制重新起始、本命令末尾停止 |
| `s_axis_cmd_read`、`s_axis_cmd_write`、`s_axis_cmd_write_multiple` | 输入 | 各 1 | 读一字节、写一字节、连续写 |
| `s_axis_cmd_valid`、`s_axis_cmd_ready` | 输入、输出 | 1、1 | 命令握手 |
| `s_axis_data_tdata`、`s_axis_data_tlast`、`s_axis_data_tvalid` | 输入 | 8、1、1 | 待写数据、写块尾、有效 |
| `s_axis_data_tready` | 输出 | 1 | 可接收写数据 |
| `m_axis_data_tdata`、`m_axis_data_tlast`、`m_axis_data_tvalid` | 输出 | 8、1、1 | 所读数据、结束标志、有效 |
| `m_axis_data_tready` | 输入 | 1 | 主机可接收读数据 |
| `scl_i`、`sda_i` | 输入 | 1、1 | 实际总线电平 |
| `scl_o`、`sda_o` | 输出 | 1、1 | 0 拉低，1 释放。环境对释放位和从机驱动位执行线与并回送输入 |
| `busy`、`bus_control`、`bus_active`、`missed_ack` | 输出 | 各 1 | 执行中、本机占有、总线通信中、从机未应答脉冲 |

每个通道在上升沿前的 valid 与 ready 同为 1 时传输一次，发送者在阻塞期间保持 valid 和载荷。允许写数据提前等待。读结果在首次有效后的下一沿或更晚握手，握手沿后清 valid。无效时的读数据和尾标志不检查。不得丢失、覆盖或重复结果。

复位沿取消在途命令和读结果，释放两根总线，所有控制和状态清零。环境至少连续复位四拍并释放总线。首个非复位沿后进入空闲，命令 ready 为 1。初始未复位状态不检查。

#### 时基与总线符号

下列是本题规定的离散时序，P 可取 1 至 65535，在完整事务内保持。用 `(C,D) × N` 表示连续 N 个沿后 `(scl_o,sda_o)` 的取值，符号及单拍动作依序紧接执行。每个普通位的高相均从释放 SCL 开始。若从机将该释放后的实际低电平额外延长 S 个时钟周期，则高相的输出长度额外增加 S 拍。主机须观察 `scl_i`，等待期间保持 SDA。对端在读入位的低相设置数据，保持到高相结束，可于 SCL 下降后释放。地址、读写位、数据和应答均可被拉伸。

| 符号 | 输出时序 |
|---|---|
| START | `(1,0) × (P+1)`，`(0,0) × (P+2)` |
| 重复 START | `(0,1) × (P+1)`，`(1,1) × (P+3)`，紧接 START |
| 主机发送位 b | `(0,b) × (P+1)`，`(1,b) × (2P+3+S)`，`(0,b) × (P+2)` |
| 主机接收位 | `(0,1) × (P+1)`，`(1,1) × (2P+4+S)`，`(0,1) × (P+2)`。在实际 SCL 高相中部读取 `sda_i` |
| STOP | `(0,0) × (P+1)`，`(1,0) × (P+3)`，`(1,1) × (P+2)` |

字节从最高位开始连续传八位。地址字节为 `{address,read}`。发送地址或写数据字节后紧接接收一位应答，0 为 ACK，1 为 NACK。若收到 NACK，在该应答符号**结束后的第一个沿**将 `missed_ack` 置 1，仅保持一拍，其余时间为 0。无论从机是否应答，后续动作一致。主机发出的 NACK 不触发此标志。

#### 命令和数据时序

- 空闲时释放总线。保持状态下本机占有总线且输出 `(0,1)`。命令 ready 在空闲或可续传时为 1，在命令执行或等待写入时为 0。握手沿就是下述首动作的第一拍。除明确的保持、等待和单拍动作外，不再插入间隔。
- 读和写操作互斥。单写忽略写数据的 tlast，连续写接收到 tlast 为 1 的字节才结束。三种操作位通常独热。同时读写的无效命令不产生操作。三者全 0 且 stop 为 1 表示单独停止，空闲时忽略。
- 空闲收到有效读写命令时，无论 start 位如何，发 START 和地址字节并取应答。若此时已检测到其他主机占用，则先接受命令，保持双线释放，直到 `bus_active` 变为 0 后的下一沿再开始 START。
- 保持总线时，地址或方向改变、或 start 为 1 均要求重复 START 并重新发地址和取应答。其余续传不再发地址。从读切换至连续写时，环境保证显式置 start。上一次为未停止的读时，先按下文发主机应答。
- **写入。** 地址应答结束后的下一沿，或无需地址的续写命令握手沿，置写数据 ready，并保持 `(0,1)`。写数据握手沿撤销 ready，下一沿开始发送该字节。若连续写尚未结束，字节应答结束后先保持 `(0,1)` 一拍，再置写数据 ready 等待下一字节。末字节应答后，若 stop 为 1 则立即执行 STOP，否则先保持 `(0,1)` 一拍，再进入写保持状态。
- **读取。** 地址应答结束后保持 `(0,1)` 一拍再接收八位。第八位符号结束后的第一拍置读结果 valid，数据为该字节，tlast 为本次读命令的 stop 位。若 stop 为 1，同一拍开始发送一位 NACK，紧接 STOP，可与读结果反压重叠。若 stop 为 0，结果产生拍先保持 `(0,1)`，下一拍进入读保持状态。此时命令 ready 在读结果握手后的下一个沿才拉高。
- **读保持。** 若下一命令续读同一地址且未强制重新起始，命令握手沿开始发送一位 ACK，随后紧接接收八位。若要停止或重新起始，先发送一位 NACK，随后紧接 STOP 或重复 START。
- **结束。** 写保持时单独停止立即发 STOP。读写保持时，如果命令 ready 已高且未提供有效命令、`stop_on_idle=1`，同一沿启动与单独停止相同的动作。单独或自动停止的首拍命令 ready 仍为 1，下一拍撤销，此时主机不追加命令。所有 STOP 符号结束后的下一沿均回到空闲。主机在上一次读数据被取走前不会发起新事务。

#### 状态与验收

- `busy` 反映前一拍是否在执行命令。空闲和保持时为 0，从空闲或保持状态发起操作的首拍仍为 0，下一拍拉高。等待其他主机、字节和应答传输、时钟拉伸、等待写数据、结果产生拍及 STOP 末拍均属于执行过程。进入空闲或保持后为 0。等待其他主机结束后发起 START 不会重新拉低 busy。
- `bus_control` 于 START 最后一拍拉高，跨保持和重复 START 保持为 1，STOP 最后一拍清零。
- `bus_active` 跟踪实际线电平，含其他主机占用。若某上升沿采样到 SCL 为 1 且 SDA 相对上次采样下降，则于下一个沿后置 1。若 SCL 为 1 且 SDA 上升，则于下一个沿后清零。其他时候保持。复位优先。

验收检查所有控制信号、总线数字波形、握手、数据和状态。有效信号有 X/Z、时间不符或未完成均失败。对端可注入反压、应答缺失、外部占用、时钟拉伸和事务中复位。多主机同时仲裁、电气模拟和亚稳态不在评测范围。主时钟时序约束见 timing.sdc。


## 补充验收条件

保留原功能、结构、几何和时序要求。同一结构网表还须按以下 SDC 通过只读 SS 时序检查，不允许重新综合。

```tcl
set_units -time ns -capacitance fF
create_clock -name core -period 0.800000000 [get_ports clk]
set_input_delay -max 0.050 -clock core [get_ports {rst s_axis_cmd_address s_axis_cmd_start s_axis_cmd_read s_axis_cmd_write s_axis_cmd_write_multiple s_axis_cmd_stop s_axis_cmd_valid s_axis_data_tdata s_axis_data_tvalid s_axis_data_tlast m_axis_data_tready scl_i sda_i prescale stop_on_idle}]
set_input_delay -min 0.0 -clock core [get_ports {rst s_axis_cmd_address s_axis_cmd_start s_axis_cmd_read s_axis_cmd_write s_axis_cmd_write_multiple s_axis_cmd_stop s_axis_cmd_valid s_axis_data_tdata s_axis_data_tvalid s_axis_data_tlast m_axis_data_tready scl_i sda_i prescale stop_on_idle}]
set_output_delay -max 0.050 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.020 [get_ports {rst s_axis_cmd_address s_axis_cmd_start s_axis_cmd_read s_axis_cmd_write s_axis_cmd_write_multiple s_axis_cmd_stop s_axis_cmd_valid s_axis_data_tdata s_axis_data_tvalid s_axis_data_tlast m_axis_data_tready scl_i sda_i prescale stop_on_idle}]
set_clock_transition 0.01 [get_clocks core]
set_load 2.0 [all_outputs]

```


所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
