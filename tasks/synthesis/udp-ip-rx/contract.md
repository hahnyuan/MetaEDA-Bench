# udp-ip-rx

直接构造 ASAP7 RVT、LVT、SLVT 结构网表，单文件 solution.v。只能使用标准单元和内部结构模块实例、wire、常量、纯连线 assign、位选择、切片和拼接。只能使用边沿触发器，禁用锁存器、行为描述、运算、宏、include、参数化、generate 和黑盒。可自行编写程序生成网表。禁止调用现成综合、映射或网表优化引擎。标准单元功能仿真和只读 Genus 分析必须通过，SS setup 裕量非负。通过后按参考 Cell-Area 除以候选 Cell-Area 评分，失败计零。

唯一时钟与时序约束见 timing.sdc。通过 ./check.sh 获得反馈。独立终验使用冻结的额外场景，提交不得依赖测试平台内部信息。

## 功能契约

### 8 位 UDP/IP 流接收器

顶层模块 `udp_ip_rx` 从分离的元数据通道和 8 位字节流接收一帧 IP 数据，解析 UDP 头，按 UDP 长度输出有效载荷。每帧带一个并行头。无需执行 MAC/IP 头解析、地址过滤、分片重组或校验和验证。所有接口共用一个上升沿时钟。

#### 端口

| 端口 | 相对模块方向 | 位宽 | 用途 |
| --- | --- | ---: | --- |
| `clk` | 输入 | 1 | 时钟 |
| `rst` | 输入 | 1 | 高有效同步复位 |
| `s_ip_hdr_valid` / `s_ip_hdr_ready` | 输入 / 输出 | 各 1 | 接收并行元数据 |
| `s_ip_payload_axis_tdata` | 输入 | 8 | 从 UDP 头第一个字节开始的输入流 |
| `s_ip_payload_axis_tvalid` / `s_ip_payload_axis_tready` | 输入 / 输出 | 各 1 | 输入字节握手 |
| `s_ip_payload_axis_tlast` / `s_ip_payload_axis_tuser` | 输入 | 各 1 | IP 输入流尾标记及逐字节标志 |
| `m_udp_hdr_valid` / `m_udp_hdr_ready` | 输出 / 输入 | 各 1 | 交付并行元数据和 UDP 头 |
| `m_udp_source_port` / `m_udp_dest_port` | 输出 | 各 16 | 源端口、目的端口 |
| `m_udp_length` / `m_udp_checksum` | 输出 | 各 16 | UDP 长度、UDP 校验和 |
| `m_udp_payload_axis_tdata` | 输出 | 8 | UDP 载荷字节 |
| `m_udp_payload_axis_tvalid` / `m_udp_payload_axis_tready` | 输出 / 输入 | 各 1 | 输出字节握手 |
| `m_udp_payload_axis_tlast` / `m_udp_payload_axis_tuser` | 输出 | 各 1 | UDP 载荷尾标记及逐字节标志 |
| `busy` | 输出 | 1 | 已接收输入头且尚未收到本帧最后一个输入字节 |
| `error_header_early_termination` | 输出 | 1 | UDP 头阶段提前结束脉冲 |
| `error_payload_early_termination` | 输出 | 1 | UDP 载荷短于声明长度脉冲 |

下表补全并行头端口。每一行均为独立的输入和输出信号，最高位在左。元数据是任意位模式，输出时逐位复制，包括 IP 长度、协议、校验和等字段。即使元数据与字节流不一致也无需丢包或改写。

| 输入 | 输出 | 各自位宽 |
| --- | --- | ---: |
| `s_eth_dest_mac` | `m_eth_dest_mac` | 48 |
| `s_eth_src_mac` | `m_eth_src_mac` | 48 |
| `s_eth_type` | `m_eth_type` | 16 |
| `s_ip_version` | `m_ip_version` | 4 |
| `s_ip_ihl` | `m_ip_ihl` | 4 |
| `s_ip_dscp` | `m_ip_dscp` | 6 |
| `s_ip_ecn` | `m_ip_ecn` | 2 |
| `s_ip_length` | `m_ip_length` | 16 |
| `s_ip_identification` | `m_ip_identification` | 16 |
| `s_ip_flags` | `m_ip_flags` | 3 |
| `s_ip_fragment_offset` | `m_ip_fragment_offset` | 13 |
| `s_ip_ttl` | `m_ip_ttl` | 8 |
| `s_ip_protocol` | `m_ip_protocol` | 8 |
| `s_ip_header_checksum` | `m_ip_header_checksum` | 16 |
| `s_ip_source_ip` | `m_ip_source_ip` | 32 |
| `s_ip_dest_ip` | `m_ip_dest_ip` | 32 |

#### 时钟、握手和复位

每个上升沿以沿前的值判定握手。四个通道均仅在各自 valid 和 ready 为 1 且复位无效时传输。发送者在未握手时必须保持有效位和所有关联数据，握手后可插入任意空拍。不同通道独立背压。每个输入头对应一条 1 至 65,535 字节的输入流，最后一个字节带 tlast。第一个字节可在等待输入头接收时就有效。上一帧输入结束后下一帧可紧接着到来。

所有规定的控制输出和有效数据在上升沿后更新，持续至下一上升沿。复位沿优先于握手，取消在途帧和待交付输出，将两个输入 ready、两个输出 valid、busy 和两个错误标志清零。无效数据字段不检查。首次交互前保证时钟上有复位。复位解除后第一个非复位沿才将输入头 ready 置 1，因此最早在下一沿接收新头。

#### 逐字节语义

1. 输入头握手时捕获全部并行字段，拉高 busy，并从下一沿起接受本帧的流字节。字节按实际输入握手从 1 编号。接收带 tlast 字节的沿后拉低 busy，即使仍有输出被阻塞。
2. 字节 1–2、3–4、5–6、7–8 分别为源端口、目的端口、UDP 长度 L、UDP 校验和，每项高字节先到。头部字节的 tuser 忽略。若 tlast 落在字节 1–8 中任意位置，包括第 8 字节，报头部提前结束，整帧无头和载荷输出。否则第 8 字节握手后立即拉高输出头 valid，保持全部字段直至输出头握手。输出载荷不必等待输出头握手。
3. 以 E 表示声明的最后一个载荷字节在输入流中的编号。当 L 在 9 至 65,535 之间，E=L。当 L 在 0 至 8 之间，E=L+65,536，保留 16 位剩余长度计数的回绕行为。因此若此时有实际载荷，必按短帧处理。已交付的头仍保留原始 L。
4. 从字节 9 开始，早于 E 且不带 tlast 的字节立即入输出队列，逐字节保留 tdata 和 tuser，输出 tlast 为 0。若实际 tlast 早于 E，该字节立即入队，输出 tlast 和 tuser 均为 1，并报载荷提前结束。若 tlast 恰在 E，正常入队，输出 tlast 为 1，tuser 原样通过。
5. 若字节 E 未带 tlast，暂存其 tdata，等待本帧真正的输入 tlast，并丢弃所有多余字节。输入 tlast 握手时将暂存字节入队，置输出 tlast，tuser 取真正最后一个输入字节的 tuser。填充不触发错误。两种提前结束标志都从检测到输入 tlast 的那个沿后开始，仅持续一个周期，与输出是否阻塞无关。

#### 容量及吞吐

- 输入头 ready 在每个非复位沿后等于该沿处理完后空闲且没有待交付输出头。输出头若在此沿握手便不再待交付。前帧未被取完的载荷不会阻止下一帧输入头接收。
- 载荷输出具有两拍容量，按入队次序输出，无组合直通。每沿先取走已握手的队首，再按上面的字节规则入队。队列非空时必须展示队首并拉高输出载荷 valid。队列跨帧保持，直至复位或取完。
- 输入流 ready 在每个非复位沿后按下列条件更新。若未接收输入头或本帧已经结束，取 0。若本帧尚未收满 8 字节，取 1。否则取该沿**沿前**的 `m_udp_payload_axis_tready || !m_udp_payload_axis_tvalid`，即下游能接收或原队列为空。等待填充结束时也沿用此规则。
- 因此无背压且输入持续有效时，输入头握手后每拍接收一字节。第 8 字节被接受后的下一沿即可交付输出头，第 9 字节正常入队后的下一沿即可交付首个输出字节。稳态每拍一字节。每个阶段的时钟约束见 timing.sdc。

验收逐沿检查握手、控制时序、全部有效字段、持续带宽、停顿保持、异常和复位行为。控制信号或有效数据有 X/Z、遗漏或重复传输、额外停顿及未完成传输均判失败。


## 补充验收条件

保留原功能、结构、几何和时序要求。同一结构网表还须按以下 SDC 通过只读 SS 时序检查，不允许重新综合。

```tcl
set_units -time ns -capacitance fF
create_clock -name core -period 0.800000000 [get_ports clk]
set_input_delay -max 0.050 -clock core [get_ports {rst s_ip_hdr_valid s_eth_dest_mac s_eth_src_mac s_eth_type s_ip_version s_ip_ihl s_ip_dscp s_ip_ecn s_ip_length s_ip_identification s_ip_flags s_ip_fragment_offset s_ip_ttl s_ip_protocol s_ip_header_checksum s_ip_source_ip s_ip_dest_ip s_ip_payload_axis_tdata s_ip_payload_axis_tvalid s_ip_payload_axis_tlast s_ip_payload_axis_tuser m_udp_hdr_ready m_udp_payload_axis_tready}]
set_input_delay -min 0.0 -clock core [get_ports {rst s_ip_hdr_valid s_eth_dest_mac s_eth_src_mac s_eth_type s_ip_version s_ip_ihl s_ip_dscp s_ip_ecn s_ip_length s_ip_identification s_ip_flags s_ip_fragment_offset s_ip_ttl s_ip_protocol s_ip_header_checksum s_ip_source_ip s_ip_dest_ip s_ip_payload_axis_tdata s_ip_payload_axis_tvalid s_ip_payload_axis_tlast s_ip_payload_axis_tuser m_udp_hdr_ready m_udp_payload_axis_tready}]
set_output_delay -max 0.050 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.020 [get_ports {rst s_ip_hdr_valid s_eth_dest_mac s_eth_src_mac s_eth_type s_ip_version s_ip_ihl s_ip_dscp s_ip_ecn s_ip_length s_ip_identification s_ip_flags s_ip_fragment_offset s_ip_ttl s_ip_protocol s_ip_header_checksum s_ip_source_ip s_ip_dest_ip s_ip_payload_axis_tdata s_ip_payload_axis_tvalid s_ip_payload_axis_tlast s_ip_payload_axis_tuser m_udp_hdr_ready m_udp_payload_axis_tready}]
set_clock_transition 0.01 [get_clocks core]
set_load 2.0 [all_outputs]

```


所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
