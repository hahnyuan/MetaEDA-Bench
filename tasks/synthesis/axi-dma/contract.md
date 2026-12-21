# axi-dma

直接构造 ASAP7 RVT、LVT、SLVT 结构网表，单文件 solution.v。只能使用标准单元和内部结构模块实例、wire、常量、纯连线 assign、位选择、切片和拼接。只能使用边沿触发器，禁用锁存器、行为描述、运算、宏、include、参数化、generate 和黑盒。可自行编写程序生成网表。禁止调用现成综合、映射或网表优化引擎。标准单元功能仿真和只读 Genus 分析必须通过，SS setup 裕量非负。通过后按参考 Cell-Area 除以候选 Cell-Area 评分，失败计零。

唯一时钟与时序约束见 timing.sdc。通过 ./check.sh 获得反馈。独立终验使用冻结的额外场景，提交不得依赖测试平台内部信息。

## 功能契约

### 双向 AXI DMA

顶层模块 `axi_dma` 无参数。读方向从存储器读出数据并形成 AXI-Stream 帧。写方向将 AXI-Stream 帧写入存储器。两个方向可同时运行，独立响应各自的反压。每个描述符对应一帧，不合并描述符。内部流水级与队列结构自定。

#### 固定接口

表中花括号将相同前缀下的各个独立端口并列，位宽顺序对应，所有多位端口都是 `[位宽-1:0]`。输入和输出均从 DUT 角度描述。顶层端口名、方向、位宽以 `solution.v` 为准。

| 端口 | 方向 | 位宽 | 含义 |
| --- | --- | --- | --- |
| `clk`、`rst` | 输入 | 1、1 | 唯一上升沿时钟、高有效同步复位 |
| `read_enable`、`write_enable` | 输入 | 1、1 | 两个方向的描述符接收使能 |
| `s_axis_read_desc_{addr,len,tag,user,valid}` | 输入 | 14、16、8、1、1 | 读描述符的起始**字地址**、字节长度、标记、用户位、有效 |
| `s_axis_read_desc_ready` | 输出 | 1 | 接受读描述符 |
| `m_axis_read_desc_status_{tag,error,valid}` | 输出 | 8、2、1 | 读完成的标记、响应错误、有效 |
| `m_axis_read_data_{tdata,tkeep,tvalid,tlast,tuser}` | 输出 | 32、4、1、1、1 | 读流数据、字节掩码、有效、帧尾、用户位 |
| `m_axis_read_data_tready` | 输入 | 1 | 下游读流接收就绪 |
| `s_axis_write_desc_{addr,len,tag,valid}` | 输入 | 14、16、8、1 | 写描述符的起始**字地址**、字节容量、标记、有效 |
| `s_axis_write_desc_ready` | 输出 | 1 | 接受写描述符 |
| `m_axis_write_desc_status_{len,tag,user,error,valid}` | 输出 | 16、8、1、2、1 | 实际写入字节数、标记、用户位、响应错误、有效 |
| `s_axis_write_data_{tdata,tkeep,tvalid,tlast,tuser}` | 输入 | 32、4、1、1、1 | 写流数据、字节掩码、有效、帧尾、用户位 |
| `s_axis_write_data_tready` | 输出 | 1 | 接受写流 |
| `m_axi_ar{addr,len,valid}` | 输出 | 14、4、1 | 读突发的起始字地址、拍数减一、有效 |
| `m_axi_arready` | 输入 | 1 | 读地址就绪 |
| `m_axi_r{data,resp,valid}` | 输入 | 32、2、1 | 读数据、读响应、有效 |
| `m_axi_rready` | 输出 | 1 | 读数据接收就绪 |
| `m_axi_aw{addr,len,valid}` | 输出 | 14、4、1 | 写突发的起始字地址、拍数减一、有效 |
| `m_axi_awready` | 输入 | 1 | 写地址就绪 |
| `m_axi_w{data,strb,last,valid}` | 输出 | 32、4、1、1 | 写数据、写字节选通、突发末拍、有效 |
| `m_axi_wready` | 输入 | 1 | 写数据就绪 |
| `m_axi_b{resp,valid}` | 输入 | 2、1 | 每个写突发的响应、有效 |
| `m_axi_bready` | 输出 | 1 | 写响应接收就绪 |

这是固定属性的 AXI4 主端子集。地址空间为 64 KiB，数据宽度 32 位，所有地址端口都只传递字节地址的位 [15:2]，即字地址 A 对应字节地址 4A。每拍一个字，递增突发，最大 16 拍，单一固定 ID。固定属性、ID、流 ID 和目的端口已省略。存储器按地址请求顺序返回规定的拍数，读末拍由 ARLEN 唯一确定，未外接 RLAST。不要求非对齐起始地址、散聚、取消命令或越过地址空间末端。描述符长度范围为 1–65,535 字节，4A 加长度不超过 65,536。并发的读写区域无重叠。

#### 时序、握手与顺序

- 各通道在上升沿采样，仅 valid 和 ready 同为 1 时传输。被阻塞的 valid 和全部载荷保持到接受或复位，包含屏蔽的字节。响应状态接口无 ready，每个有效沿就是一个独立完成事件，可以连续出现。复位后 valid 和 ready 必须已知，有效事务的控制和参与传输的数据位不得有 X/Z。
- 同步复位优先于握手。复位沿之后清空所有未完成事务、缓存和状态，描述符 ready 和所有输出 valid 清零。外部总线及流端同步取消旧事务，已写入的存储器内容保留。上电时先复位，运行中也可复位。
- 使能只控制相应描述符的接收。使能低至少一拍后不得握手，已接受的操作继续。环境在关闭使能的第一拍不发新描述符，随后可在关闭期间提前给出并保持 valid 直到使能打开和请求被接受。允许接收端对使能变化有一拍响应时间。
- 两个方向分别按接受顺序处理描述符、完成状态和帧。标记仅用于返回，允许重复。可将多笔请求排队，也可通过 ready 反压后续描述符。禁止未接受请求就发出对应地址或传输。写数据最早从相应描述符握手后的下一拍开始提供，不必等到 AW。允许地址和数据独立握手，包括写数据先于写地址。对端可独立停顿任一通道。
- 一个描述符内每次必须选取合法的最大突发。对当前字地址 A 和剩余字节数 N，拍数为 `min(16, 1024 - (A mod 1024), ceil(N/4))`。每个 ARLEN/AWLEN 均编码为拍数减一。下一突发从上次地址加本次拍数处开始。禁止跨 4 KiB 边界、额外读写、地址跳过或重复。输入流提前结束时的写突发规则见下文。

#### 数据和完成状态

每个字按小端排列，第 i 个字节占位 `[8*i +: 8]`，由掩码位 i 控制。帧内非尾拍的掩码始终为 `1111`。尾拍按有效字节数 1、2、3、4 分别使用 `0001`、`0011`、`0111`、`1111`。屏蔽字节不要求特定值。

读方向按 R 通道实际接受的数据顺序输出，准确输出描述符字节数，只有整个描述符的最后一拍置 TLAST。每拍 TUSER 等于描述符 user。接收最后一个 R 传输的上升沿记为 t，则在 t+1 采到一次读完成状态，返回 tag 和汇总响应。此状态与最后一个流输出握手可以不同步。流端受阻时已接收数据必须保留。

写方向按描述符顺序接收非空帧。实际写入数量为帧有效字节数与描述符容量的较小者。每个突发的最后一个 W 传输都必须置 WLAST，其余不置。只选通应写字节，绝不能修改其他字节。写数据按实际接受的流数据顺序给出。

- 若帧提前结束，当前写突发按描述符容量计算原长度，帧尾之后该突发内的剩余拍使用全零 WSTRB。不得再发此描述符的后续突发。
- 若帧超过容量，最后写入拍仅选通容量允许的字节，此后继续接收并丢弃多余数据直至 TLAST。该操作不会写入额外地址，不影响下一帧。
- 每个写突发的地址和全部数据均传输后，外部按序提供一个 B 响应。最后一个突发 B 响应在 t 被接受时，t+1 必须采到一次写完成状态，返回该描述符的实际写入字节数、tag、含最后一个被写入字节的输入拍的 TUSER 和汇总响应。

每个方向独立汇总。RRESP 和 BRESP 只会取 `00`（OKAY）、`10`（SLVERR）、`11`（DECERR）。发生错误仍传输全部数据，错误不触发重试或撤销，读数据按实际输入转发，写字节数按实际选通统计。状态返回该描述符内按握手顺序最后一个非零错误码，若无则返回零。后续描述符重新汇总。

#### 可观察性能要求

以下轮次的第一个上升沿记为 0。两个方向第 1 沿开始同时提供描述符，第 3 沿同时打开使能。存储器始终接受地址，每个读请求握手后下一拍起连续给出数据，写突发收齐后的下一拍起即可返回 B。写流在接受描述符后下一拍起连续发送。双方按握手推进。

1. 无阻塞双向各 64 字节，均在 4 KiB 页内。R、读流输出、写流输入、W 各自必须实现连续 16 拍传输，读流和 W 的首次传输均不晚于第 15 沿，数据、地址和状态全部完成不晚于第 35 沿。
2. 双向长帧，读 273 字节、写 201 字节。WREADY 在第 54 沿前持续为零，读流 TREADY 在第 68 沿前持续为零，随后均持续为一。第 53 沿结束前至少接收 16 拍写流，第 67 沿结束前至少接收 16 拍 R 数据。解除反压后不得丢失缓存内容。
3. 其他轮次包含多笔顺序请求、独立的有界反压与输入气泡、短帧、长帧和错误响应。每个完整轮次包含 8 个结束检查沿在内的上限为 `256 + 8 × (R 总拍数 + W 总拍数 + 写流输入总拍数)`。禁止超时、额外副作用及重复完成。功能仿真使用零延时逻辑，实际时钟目标见 timing.sdc。


## 补充验收条件

保留原功能、结构、几何和时序要求。同一结构网表还须按以下 SDC 通过只读 SS 时序检查，不允许重新综合。

```tcl
set_units -time ns -capacitance fF
create_clock -name core -period 1.200000000 [get_ports clk]
set_input_delay -max 0.050 -clock core [get_ports {rst read_enable write_enable s_axis_read_desc_addr s_axis_read_desc_len s_axis_read_desc_tag s_axis_read_desc_user s_axis_read_desc_valid m_axis_read_data_tready s_axis_write_desc_addr s_axis_write_desc_len s_axis_write_desc_tag s_axis_write_desc_valid s_axis_write_data_tdata s_axis_write_data_tkeep s_axis_write_data_tvalid s_axis_write_data_tlast s_axis_write_data_tuser m_axi_awready m_axi_wready m_axi_bresp m_axi_bvalid m_axi_arready m_axi_rdata m_axi_rresp m_axi_rvalid}]
set_input_delay -min 0.0 -clock core [get_ports {rst read_enable write_enable s_axis_read_desc_addr s_axis_read_desc_len s_axis_read_desc_tag s_axis_read_desc_user s_axis_read_desc_valid m_axis_read_data_tready s_axis_write_desc_addr s_axis_write_desc_len s_axis_write_desc_tag s_axis_write_desc_valid s_axis_write_data_tdata s_axis_write_data_tkeep s_axis_write_data_tvalid s_axis_write_data_tlast s_axis_write_data_tuser m_axi_awready m_axi_wready m_axi_bresp m_axi_bvalid m_axi_arready m_axi_rdata m_axi_rresp m_axi_rvalid}]
set_output_delay -max 0.050 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.020 [get_ports {rst read_enable write_enable s_axis_read_desc_addr s_axis_read_desc_len s_axis_read_desc_tag s_axis_read_desc_user s_axis_read_desc_valid m_axis_read_data_tready s_axis_write_desc_addr s_axis_write_desc_len s_axis_write_desc_tag s_axis_write_desc_valid s_axis_write_data_tdata s_axis_write_data_tkeep s_axis_write_data_tvalid s_axis_write_data_tlast s_axis_write_data_tuser m_axi_awready m_axi_wready m_axi_bresp m_axi_bvalid m_axi_arready m_axi_rdata m_axi_rresp m_axi_rvalid}]
set_clock_transition 0.01 [get_clocks core]
set_load 2.0 [all_outputs]

```


所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
