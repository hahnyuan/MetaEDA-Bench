# rv32im-core

直接构造 ASAP7 RVT、LVT、SLVT 结构网表，单文件 solution.v。只能使用标准单元和内部结构模块实例、wire、常量、纯连线 assign、位选择、切片和拼接。只能使用边沿触发器，禁用锁存器、行为描述、运算、宏、include、参数化、generate 和黑盒。可自行编写程序生成网表。禁止调用现成综合、映射或网表优化引擎。标准单元功能仿真和只读 Genus 分析必须通过，SS setup 裕量非负。通过后按参考 Cell-Area 除以候选 Cell-Area 评分，失败计零。

唯一时钟与时序约束见 timing.sdc。通过 ./check.sh 获得反馈。独立终验使用冻结的额外场景，提交不得依赖测试平台内部信息。

## 功能契约

# RV32IM processor with a shared memory port

Implement `rv32im_core` in one self-contained synthesizable SystemVerilog file. The processor runs 32-bit integer code with multiplication and division, issues instruction and data transactions over one port, and stops on a defined set of exceptions. The external memory and program are provided by the environment. Internal organization is free.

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

保留原功能、结构、几何和时序要求。同一结构网表还须按以下 SDC 通过只读 SS 时序检查，不允许重新综合。

```tcl
set_units -time ns -capacitance fF
create_clock -name core -period 1.350000000 [get_ports clk]
set_input_delay -max 0.0 -clock core [get_ports {resetn ready rdata}]
set_input_delay -min 0.0 -clock core [get_ports {resetn ready rdata}]
set_output_delay -max 0.0 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.01 [get_ports {resetn ready rdata}]
set_clock_transition 0.01 [get_clocks core]
set_load 1.0 [all_outputs]

```


所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
