# rv32im-core

给定最终收敛版图删除时钟树、全部信号走线和 filler 后的布局，自行构建时钟树并完成时钟布线。
提交完整 solution.def。已有数据单元（包括寄存器及数据缓冲器）的型号、位置、方向和连接固定；
core、I/O、供电固定。仅允许新增 PDK 内 BUF/HB/INV 时钟单元及其连接、布线。
不得修改数据逻辑、retiming、新增门控或生成时钟；所有接收端须保持原时钟极性。

入口要求布局合法、时钟连接和布线完整、无真实开短路、SS/FF 时钟 transition 满足有效库约束。
随后环境正常进行详细布线、postRoute setup/hold 和 DRC 修复，不再次执行 CTS；
数据冻结只限制候选提交，不限制工具正常的后续优化。最终要求功能通过、合法布局、连接完整、
SS setup/FF hold 非负、TNS=0、时钟 transition 满足库约束。硬门槛失败得 0；几何 DRV 按 k=100 连续评分。
不额外设置 fanout、skew 或插入延迟门槛，记录这些时钟指标。
入口以固定时钟接收端数、最终以输入全部普通信号端点数归一化：S=1/(1+1000*DRC/N/100)，总分 sqrt(S入口*S最终)。
原生导入后检查结构，允许无害 dangling wire；导入 ERROR 和丢线提示仅作诊断反馈，按实际导入结果验收，工具执行失败仍失败。有效提交 status=pass，drc_clean 单独标记是否清零。

信号 M2–M7，供电最高 M8；固定使用 ASAP7 7p5t_28 PDK。建议使用 Genus 和 Innovus 23.14 复现实验，也可使用其他兼容版本。
禁止调用现成商业或开源 CTS、布局、布线、ECO 引擎；允许自写算法及使用固定检查入口。

使用 ./check.sh 获得反馈，独立终验追加保留场景。

## 功能契约

# RV32IM processor with a shared memory port

The supplied netlist implements `rv32im_core`. Submit only `solution.def`. The processor runs 32-bit integer code with multiplication and division, issues instruction and data transactions over one port, and stops on a defined set of exceptions. The external memory and program are provided by the environment. Internal organization is free.

## Ports

| Port | Direction | Bits | Meaning |
| --- | --- | ---: | --- |
| `clk` | input | 1 | Sole clock, rising edge |
| `resetn` | input | 1 | Synchronous active-low reset |
| `req` | output | 1 | Request valid |
| `fetch` | output | 1 | Instruction read when high, data access when low |
| `word_addr` | output | 30 | Bits 31 through 2 of the byte address |
| `wdata` | output | 32 | Store payload in the selected byte lanes |
| `wstrb` | output | 4 | Byte write enables, zero for every read |
| `ready` | input | 1 | Completion on this edge |
| `rdata` | input | 32 | Complete aligned word for a read completing on this edge |
| `halted` | output | 1 | Terminal exception reached, bus idle until reset |

Each rising edge with reset asserted cancels pending work, clears both `req` and `halted`, and takes precedence over a transfer. Reset is driven away from the sampling edge for at least four rising edges. A pending request can be interrupted and the environment may replace memory contents during reset. Restart at byte PC zero. Register x0 always reads zero. All other registers and inactive payloads may start unspecified. Programs initialize registers before using them.

## Architectural profile

Use standard RISC-V RV32I and M encodings, 32-bit instructions, 32 integer registers and little-endian memory. The required operations are listed below.

| Group | Instructions |
| --- | --- |
| Upper immediate | LUI, AUIPC |
| Immediate ALU | ADDI, SLTI, SLTIU, XORI, ORI, ANDI, SLLI, SRLI, SRAI |
| Register ALU | ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND |
| Control | JAL, JALR, BEQ, BNE, BLT, BGE, BLTU, BGEU |
| Memory | LB, LH, LW, LBU, LHU, SB, SH, SW, FENCE |
| Product | MUL, MULH, MULHSU, MULHU |
| Quotient and remainder | DIV, DIVU, REM, REMU |
| Terminal instructions | ECALL, EBREAK |

All integer additions, addresses and results wrap modulo 2³². Use the low five bits of shift amounts. Sign-extend ordinary I, S, B and J immediates before use, including SLTIU. AUIPC, branches and JAL use the current PC as their base. Both jump types link PC+4. JALR adds the immediate to the old source value, including when destination and source coincide, then clears bit zero. All executed instruction addresses are word-aligned. The system has no external interrupts, CSRs, privilege changes, compressed instructions or self-modifying code.

M instructions use opcode 0x33 and funct7 0x01. In increasing funct3 order, MUL returns the low 32 bits, and MULH, MULHSU and MULHU return the high 32 bits of the full 64-bit product for signed × signed, signed × unsigned and unsigned × unsigned operands respectively. DIV and DIVU return the signed and unsigned quotient. REM and REMU return the corresponding remainder. Signed division truncates toward zero and a nonzero signed remainder has the dividend's sign. For a zero divisor both quotients are 0xffffffff and both remainders equal the dividend. Signed 0x80000000 divided by −1 returns 0x80000000 with remainder zero. These cases continue execution normally.

ECALL (0x00000073), EBREAK (0x00100073), the illegal words 0x00000000 and 0xffffffff, and every misaligned halfword or word data access cause terminal exceptions. Other reserved encodings and invalid instruction targets are outside the profile. A faulting instruction must cause no data request. All older data transfers must complete and no younger data transfer may issue. An in-flight instruction request must complete before reporting the halt. Assert `halted` with `req=0` and retain both values until reset.

## Shared-port protocol

- Present the request and its fields independently of `ready` and `rdata`. One transfer completes at each rising edge with `resetn && req && ready`. Between transfers the port can remain busy or go idle. Only one request may be pending. A read returns data directly at the completion edge. All other read data is arbitrary.
- Hold `req`, `fetch`, `word_addr`, `wstrb` and any enabled store bytes stable through a wait and until acceptance or reset. Required fields and both status outputs must be known. Disabled byte lanes and payloads while idle are ignored. In fast mode every active request succeeds immediately. In delayed mode each request can wait for zero to three cycles before completion. The memory can keep `ready` low when idle.
- For byte address A, drive `word_addr=A>>2`. Lane zero contains bits 7 through 0. Stores use `wstrb` equal to 1, 3 or 15 shifted left by A modulo 4 for byte, halfword or word stores. Place the corresponding low bits of rs2 in the enabled lanes. Loads select the requested bytes of the returned word and extend according to the opcode. A load to x0 still performs its read.
- Instruction fetches are read-only and may be speculative. Fetch every executed instruction from its actual address after reset before using it. Reuse of already fetched code is allowed. Data and code occupy disjoint regions with no aliases. For each executed, aligned load or store, issue exactly one data transaction in program order. FENCE maintains this order and has no transfer of its own. Speculative data requests, repeated transfers, merged stores and wrong-path side effects fail.

## Observable timing

Count rising edges starting at 1 on release of reset. Present the first request, an instruction fetch from zero, by edge 8 inclusive. Every data transfer must complete within a cumulative budget for the dynamic instruction prefix through its load or store. The first cycle with `halted=1` must also meet this budget for the prefix through the terminal instruction.

Start each program with 32 cycles of allowance. Add the following weights once for each dynamic instruction in the prefix, including its last instruction. In delayed mode add a further 12 cycles per instruction. All bounds are inclusive.

| Instruction | Cycles added |
| --- | ---: |
| MUL | 27 |
| MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU | 44 |
| Jumps and conditional branches | 8 |
| Loads and stores, including misaligned ones | 7 |
| All other operations, including ECALL, EBREAK and illegal terminal words | 4 |

These are cumulative limits. An individual instruction may take more cycles if the prefix meets its deadline. Tests include long dependent arithmetic, load/store streams, each class of multiply and divide, signatures interleaved with computation, control redirects, reset cancellation, traps and varying memory delays. The physical clock constraint is specified separately in `timing.sdc`.


## 补充验收条件

保留原功能、结构、几何和时序要求。在最终物理实现上重新提取 RC。SS setup 增加 150 ps 时钟不确定度，FF hold 增加 2.5 ps 时钟不确定度，两者最差裕量均须非负，不允许在此检查中改动设计。

所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
