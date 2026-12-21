# rvx-uart

直接构造 ASAP7 RVT、LVT、SLVT 结构网表，单文件 solution.v。只能使用标准单元和内部结构模块实例、wire、常量、纯连线 assign、位选择、切片和拼接。只能使用边沿触发器，禁用锁存器、行为描述、运算、宏、include、参数化、generate 和黑盒。可自行编写程序生成网表。禁止调用现成综合、映射或网表优化引擎。标准单元功能仿真和只读 Genus 分析必须通过，SS setup 裕量非负。通过后按参考 Cell-Area 除以候选 Cell-Area 评分，失败计零。

唯一时钟与时序约束见 timing.sdc。通过 ./check.sh 获得反馈。独立终验使用冻结的额外场景，提交不得依赖测试平台内部信息。

## 功能契约

### 全双工 UART 和寄存器接口

顶层 `rvx_uart` 是单时钟 8N1 串口。收发可同时运行。所有时序由唯一时钟 `clk` 的上升沿定义，`uart_rx` 是已满足本模块输入时序的数字采样值。测试覆盖寄存器、发送和接收的独立操作及并发操作。

#### 端口

| 信号 | 方向 | 位宽 | 含义 |
|---|---|---:|---|
| `clk` | 输入 | 1 | 时钟 |
| `reset_n` | 输入 | 1 | 同步低有效复位 |
| `rw_address` | 输入 | 5 | 读写共享的字节地址 |
| `read_request` | 输入 | 1 | 发起读 |
| `read_response` | 输出 | 1 | 读应答 |
| `read_data` | 输出 | 32 | 读数据 |
| `write_request` | 输入 | 1 | 发起写 |
| `write_strobe` | 输入 | 4 | 低位连续字节选通编码 |
| `write_data` | 输入 | 32 | 写数据 |
| `write_response` | 输出 | 1 | 写应答 |
| `uart_rx` | 输入 | 1 | 串行输入，空闲为高 |
| `uart_tx` | 输出 | 1 | 串行输出，空闲为高 |
| `uart_irq` | 输出 | 1 | 接收字节待读，高有效 |

#### 寄存器访问

每个上升沿独立受理一次读、一次写，两个请求可以同时有效。连续高电平对应连续访问。下述应答和结果在受理沿后立即可见。所有输出在两个上升沿之间保持不变。测试从至少一个有效复位沿开始。

- 复位优先，忽略全部请求，立即中断收发，清零分频值、接收字节、两路应答、读数据和中断，串行输出回到高电平。
- 非复位沿，`read_response=read_request`。读请求返回该沿**之前**的寄存器值。无读请求时 `read_data=0`。
- 当且仅当非复位且 `write_request=1` 且 `write_strobe` 为十六进制 1、3、F 之一时，写请求有效，`write_response=1`。三种编码均传递全部写数据。其余编码均不应答、不写入。对只读、保留地址以及发送繁忙或禁用时的有效写仍要应答。
- 所有地址按完整 5 位匹配。读写并发时先读旧值，再观察写入或读清除的副作用。

| 十六进制地址 | 读取 | 有效写 |
|---|---|---|
| 00 | 0 | 发送空闲且已启用时，装入 `write_data[7:0]`，否则丢弃 |
| 04 | 接收字节零扩展至 32 位 | 无操作 |
| 08 | 位 0 表示发送空闲且分频值非零，位 1 是 `uart_irq`，其余位为零 | 无操作 |
| 0C | 当前 32 位无符号每比特周期数 B | 整个 B 替换为 `write_data` |
| 其余 | 0 | 无操作 |

#### 分频和发送

收发判断均使用当前沿之前的 B。B 为 0 时，在本沿取消所有收发活动，串行输出置高，接收字节和中断清零。写入新分频值从**下一上升沿**起影响收发，不回溯本沿动作。状态读始终返回沿前值。

B 为非零时，若发送空闲，在有效发送写入沿 t 后立即输出低电平起始位，随后按最低位优先发送 8 位数据和一个高电平停止位。固定 B 时每个位持续 B 拍，停止位结束于 t+10B 沿后。该沿之前仍为忙，发往 00 的写被丢弃，最早在 t+10B+1 装入下一帧。无排队或重发。分频值改变时保留当前位已持续的拍数，若在某沿之前当前位已经持续至少 B 拍，该沿后进入下一位，该位持续时间重新起算。

#### 接收和中断

- B 非零且无中断时，空闲接收器在每个上升沿采样输入。连续低电平达到 `max(1, floor(B/2))` 个采样沿时确认起始，确认沿记为 s。确认前遇到高电平清除已累计低电平拍数。
- 固定 B 时，在 s+B、s+2B、…、s+8B 采样数据位 0 至 7。在 s+9B 沿后发布接收字节并拉高 `uart_irq`。停止位电平不校验，不产生帧错误标志。改变 B 时保留已累计拍数。每沿用最新生效的门槛判断，距上次确认或采样至少 B 拍就采样下一位并重新起算，起始确认门槛也随 B 调整。
- `uart_irq=1` 时保留字节并忽略所有串行输入，直至读 04。读 04 在中断已置位时清除中断，保留字节，该沿仍忽略串行输入，下一沿才重新检测起始。读状态或写 04 均不清除。若读 04 恰与新字节发布同沿，返回旧字节，新字节和中断正常产生。
- B 非零时上述规则适用于全 32 位取值，包括 1、2 和奇数。

验收逐拍检查全部输出及沿间保持，涵盖禁用、打断复位、分频变化、连续访问、并发通信、误起始、待读阻塞和应答边界。任意有效检查时的 X/Z 或额外等待均失败。静态时序约束见 timing.sdc。


## 补充验收条件

保留原功能、结构、几何和时序要求。同一结构网表还须按以下 SDC 通过只读 SS 时序检查，不允许重新综合。

```tcl
set_units -time ns -capacitance fF
create_clock -name core -period 0.800000000 [get_ports clk]
set_input_delay -max 0.050 -clock core [get_ports {reset_n rw_address read_request write_data write_strobe write_request uart_rx}]
set_input_delay -min 0.0 -clock core [get_ports {reset_n rw_address read_request write_data write_strobe write_request uart_rx}]
set_output_delay -max 0.050 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.020 [get_ports {reset_n rw_address read_request write_data write_strobe write_request uart_rx}]
set_clock_transition 0.01 [get_clocks core]
set_load 2.0 [all_outputs]

```


所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
