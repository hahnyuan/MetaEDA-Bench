# packet-switch

直接构造 ASAP7 RVT、LVT、SLVT 结构网表，单文件 solution.v。只能使用标准单元和内部结构模块实例、wire、常量、纯连线 assign、位选择、切片和拼接。只能使用边沿触发器，禁用锁存器、行为描述、运算、宏、include、参数化、generate 和黑盒。可自行编写程序生成网表。禁止调用现成综合、映射或网表优化引擎。标准单元功能仿真和只读 Genus 分析必须通过，SS setup 裕量非负。通过后按参考 Cell-Area 除以候选 Cell-Area 评分，失败计零。

唯一时钟与时序约束见 timing.sdc。通过 ./check.sh 获得反馈。独立终验使用冻结的额外场景，提交不得依赖测试平台内部信息。

## 功能契约

# 三源三目标读写互联

实现固定端口的 `packet_switch`。它将三个发起端 S0～S2 接入三个目标端 M0～M2。每端都有 AXI4-Lite 风格的 AW、W、B、AR、R 五个独立通道。每笔读写只有一拍数据，无突发和外部事务 ID。需要支持多笔在途操作、独立目标并发、目标竞争和任意通道停顿。

## 接口

`clk` 和 `rst` 均为 1 位输入，分别为唯一的上升沿时钟和高有效同步复位。其余每个端口都是三个字段打包成的向量。单端字段宽度为 w 时，编号 i 对应 `[i*w +: w]`，0 号占最低位。表内方向均相对于本模块，位宽为整个向量的位宽。

| 通道 | S 侧端口 | 方向 | 位宽 | M 侧端口 | 方向 | 位宽 | 含义 |
|---|---|---|---:|---|---|---:|---|
| AW | `s_axil_awaddr` | 入 | 48 | `m_axil_awaddr` | 出 | 42 | 写地址 |
| AW | `s_axil_awprot` | 入 | 9 | `m_axil_awprot` | 出 | 9 | 写属性 |
| AW | `s_axil_awvalid` | 入 | 3 | `m_axil_awvalid` | 出 | 3 | 写地址有效 |
| AW | `s_axil_awready` | 出 | 3 | `m_axil_awready` | 入 | 3 | 写地址就绪 |
| W | `s_axil_wdata` | 入 | 96 | `m_axil_wdata` | 出 | 96 | 写数据 |
| W | `s_axil_wstrb` | 入 | 12 | `m_axil_wstrb` | 出 | 12 | 写字节选通 |
| W | `s_axil_wvalid` | 入 | 3 | `m_axil_wvalid` | 出 | 3 | 写数据有效 |
| W | `s_axil_wready` | 出 | 3 | `m_axil_wready` | 入 | 3 | 写数据就绪 |
| B | `s_axil_bresp` | 出 | 6 | `m_axil_bresp` | 入 | 6 | 写响应码 |
| B | `s_axil_bvalid` | 出 | 3 | `m_axil_bvalid` | 入 | 3 | 写响应有效 |
| B | `s_axil_bready` | 入 | 3 | `m_axil_bready` | 出 | 3 | 写响应就绪 |
| AR | `s_axil_araddr` | 入 | 48 | `m_axil_araddr` | 出 | 42 | 读地址 |
| AR | `s_axil_arprot` | 入 | 9 | `m_axil_arprot` | 出 | 9 | 读属性 |
| AR | `s_axil_arvalid` | 入 | 3 | `m_axil_arvalid` | 出 | 3 | 读地址有效 |
| AR | `s_axil_arready` | 出 | 3 | `m_axil_arready` | 入 | 3 | 读地址就绪 |
| R | `s_axil_rdata` | 出 | 96 | `m_axil_rdata` | 入 | 96 | 读数据 |
| R | `s_axil_rresp` | 出 | 6 | `m_axil_rresp` | 入 | 6 | 读响应码 |
| R | `s_axil_rvalid` | 出 | 3 | `m_axil_rvalid` | 入 | 3 | 读响应有效 |
| R | `s_axil_rready` | 入 | 3 | `m_axil_rready` | 出 | 3 | 读响应就绪 |

## 传输与复位

- 每个通道每个端口在上升沿独立采样。仅当该端口的 VALID 与 READY 同为 1 时传输一次。发送方提供有效项后必须保持 VALID 和全部载荷，直至握手。发送方不能等接收方先置 READY 才提供已经可发的项。允许连续周期握手。接收方可按容量施加背压。
- 若输入项在上升沿 t 被接收，依赖它的输出最早在上升沿 t+1 采样时有效。M 侧 AW 依赖 S 侧 AW，AR 依赖 AR。M 侧 W 依赖对应的 S 侧 AW 和 W。合法访问的 S 侧 B 或 R 依赖对应的 M 侧响应握手。无效地址的本地响应遵守下文的输入依赖。其余延迟可变。
- 复位优先于全部握手。一个采到 `rst=1` 的上升沿就要清空全部在途状态，沿后五组输出 VALID 全部为零。外部同时取消未完成请求和响应。释放复位后禁止重发旧项。正常工作期间，所有输出握手位和有效输出载荷均须为已知值。VALID 为零时不检查载荷。

## 寻址、写配对与响应

S 侧地址为 16 位字节地址。所有源都可访问所有目标，地址的低 14 位为目标局部偏移。低两位按原样传递，无对齐限制。三个 PROT 位只随地址传送，不改变译码。

| 地址范围（含端点） | 目的端 | 动作 |
|---|---|---|
| `0000`～`3fff` | M0 | 转发地址 `[13:0]` |
| `4000`～`7fff` | M1 | 转发地址 `[13:0]` |
| `8000`～`bfff` | M2 | 转发地址 `[13:0]` |
| `c000`～`ffff` | 本地译码错误 | 不向任何目标发出该请求 |

1. 每个源的第 k 次 AW 握手与第 k 次 W 握手配成一笔写，包含错误地址的写也占用一对。两者可任一先到，也可相隔多拍。目标侧按端口使用相同配对规则。每笔合法写必须恰好转发一次 AW 和一次 W 到同一目标。目标侧两次握手可按任意先后顺序发生，必须保持配对。全部 32 位数据和 4 位 WSTRB 原样转发，即使 WSTRB 为零也须发出写。选通位 j 对应数据位 `[8*j +: 8]`。
2. 每笔合法读恰好转发一次 AR。对于固定的源和目标，读地址序列保持该源的读入序，写地址和数据序列保持写入序。不同源可交错。不同目标间不限定请求发出的先后。读和写之间没有顺序约束。
3. 每个目标在收到对应的 AW 和 W 后才可返回 B，在收到 AR 后才可返回 R。每个方向按本目标的请求顺序逐笔应答，最早在请求所需握手的下一拍有效，延迟可更长。各个目标和两个方向之间互不限定响应顺序。每个响应都必须恰好一次返回原源端。2 位响应码的四种位模式全部原样传递，R 的全部 32 位数据也始终原样传递，包括目标给出错误码的情况。
4. 本地译码错误的读在接收 AR 后返回 `RRESP=11`、`RDATA=0`。错误写必须接收并丢弃对应 W，在 AW 和 W 均已接收后返回 `BRESP=11`。所有这些本地响应同样至少间隔一拍，不能消耗任何合法访问的目标响应。
5. 每个源的 B 按该源的 AW 顺序返回，R 按该源的 AR 顺序返回，包括跨目标和本地错误。后发先到的响应可以缓冲，也可在目标侧阻塞。不得串源、遗漏、重复、提前响应或发出多余传输。

## 仲裁与进度

同一目标上的竞争须公平解决。发起端持续提供请求，且所需的其他通道最终都能传输时，每个请求均应完成。无指定首选端口或唯一仲裁次序。下表给出可复验的性能要求，周期自开始提供该批输入的首个上升沿起算，直到最后一个源响应握手，包含首尾周期。各批从空闲状态开始。除表内说明外，三个源在读、写两个方向同时连续提供请求，AW 与 W 各自连续提供，源响应与目标请求 READY 常高。目标于每笔请求接收完整的下一拍起按序连续提供可用响应。

| 条件 | 要求 |
|---|---|
| 每个 Si 访问 Mi，各 24 读和 24 写 | 全部 144 个响应在 144 周期内完成 |
| 三源均访问 M1，各 24 读和 24 写 | 384 周期内完成。逐周期分别累计每个源被 M1 接收的 AW、AR 数，任一方向任意两源之差不超过 4 |
| 每个 Si 访问 Mi，各 16 读和 16 写。前 48 周期全部目标不提供响应 | 第 48 周期结束时每个目标至少已接收 4 个 AW、4 个 W 和 4 个 AR。192 周期内完成全部访问 |
| 每个 Si 访问 Mi，各 16 读和 16 写。前 60 周期 M0 不接收 AW 和 AR，M1 不接收 W，S1 不接收 R | 第 60 周期采样时上述四个通道均须已提供有效项，S2 至少已完成 6 读和 6 写。240 周期内全部完成 |
| 三个源各向同编号目标发一笔写，无读。三路 AW 和 W 从首周期同时提供，各自保持到握手。目标 AWREADY、WREADY 恒为 1，目标收到完整写的下一周期起提供 B。三路源 BREADY 在第 1～40 周期均为 0，第 41 周期起为 1 | 每个源最迟在第 32 周期采样时必须看到 BVALID 为 1 且 BRESP 正确。从首次有效起保持这两个字段不变，直到第 41 周期三路均完成握手。 |

另检查单向流量、重复访问、所有区域边界、复位打断、独立随机请求间隔与背压。混合流量每源每方向最多 N 笔，同批预算为至少 `48 × N` 周期。测试环境会给予每个通道传输机会。验证按实际握手对照每个有效项，未完成、违反停顿稳定性、未知有效载荷及超出对应预算均失败。无需复现特定内部结构或无关的空闲波形。


## 补充验收条件

保留原功能、结构、几何和时序要求。同一结构网表还须按以下 SDC 通过只读 SS 时序检查，不允许重新综合。

```tcl
set_units -time ns -capacitance fF
create_clock -name core -period 1.200000000 [get_ports clk]
set_input_delay -max 0.050 -clock core [get_ports {rst s_axil_awaddr s_axil_awprot s_axil_awvalid s_axil_wdata s_axil_wstrb s_axil_wvalid s_axil_bready s_axil_araddr s_axil_arprot s_axil_arvalid s_axil_rready m_axil_awready m_axil_wready m_axil_bresp m_axil_bvalid m_axil_arready m_axil_rdata m_axil_rresp m_axil_rvalid}]
set_input_delay -min 0.0 -clock core [get_ports {rst s_axil_awaddr s_axil_awprot s_axil_awvalid s_axil_wdata s_axil_wstrb s_axil_wvalid s_axil_bready s_axil_araddr s_axil_arprot s_axil_arvalid s_axil_rready m_axil_awready m_axil_wready m_axil_bresp m_axil_bvalid m_axil_arready m_axil_rdata m_axil_rresp m_axil_rvalid}]
set_output_delay -max 0.050 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.020 [get_ports {rst s_axil_awaddr s_axil_awprot s_axil_awvalid s_axil_wdata s_axil_wstrb s_axil_wvalid s_axil_bready s_axil_araddr s_axil_arprot s_axil_arvalid s_axil_rready m_axil_awready m_axil_wready m_axil_bresp m_axil_bvalid m_axil_arready m_axil_rdata m_axil_rresp m_axil_rvalid}]
set_clock_transition 0.01 [get_clocks core]
set_load 2.0 [all_outputs]

```


所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
