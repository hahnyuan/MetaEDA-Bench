# rv32i-core

在 solution.v 中提交单个自包含 SystemVerilog 可综合实现。支持子模块。禁止 DW/CW、外部 IP、宏、include、仿真系统任务和测试平台层次引用。允许 $signed、$unsigned、$clog2。通过标准包括独立功能和协议仿真、Genus high effort 综合、SS setup 裕量非负以及综合后门级功能回放。允许工具 retiming。

唯一时钟与时序约束见 timing.sdc。通过 ./check.sh 获得反馈。独立终验使用冻结的额外场景，提交不得依赖测试平台内部信息。

## 功能契约

### RV32I CPU core

Implement a single-issue RV32I integer core for a Harvard system. The target workload is a five-stage in-order pipeline with operand forwarding. Internal stage boundaries are free. The externally observable requirements are architectural results, ordered bus transactions, correct hazard handling, and the throughput bound below. No memory or external IP is part of the core.

#### Top-level interface

The module is `rv32i_core`. All inputs and outputs are active high except `rst_n`. Sample transfers at the rising edge of `clk`.

| Signal | Direction | Bits | Meaning |
| --- | --- | ---: | --- |
| clk | input | 1 | Sole positive-edge clock |
| rst_n | input | 1 | Asynchronous active-low reset |
| imem_addr | output | 30 | Instruction **word address**, PC bits 31 through 2 |
| imem_req | output | 1 | Request instruction |
| imem_ack | input | 1 | Instruction available on this edge |
| imem_data | input | 32 | Instruction for current imem_addr when acknowledged |
| dmem_cyc | output | 1 | Data bus active, may remain asserted between transfers |
| dmem_stb | output | 1 | Present a data request |
| dmem_we | output | 1 | Write if 1, read if 0 |
| dmem_addr | output | 32 | Full effective **byte address**, including the low bits |
| dmem_wdata | output | 32 | Store payload aligned to selected byte lanes |
| dmem_sel | output | 4 | Byte enables for both reads and writes |
| dmem_stall | input | 1 | Reject this request for one cycle |
| dmem_ack | input | 1 | Complete the outstanding accepted request |
| dmem_rdata | input | 32 | Entire naturally aligned little-endian word on read completion |

Reset cancels outstanding work, clears `imem_req`, `dmem_cyc` and `dmem_stb` asynchronously, and restarts at PC zero. Reset is asserted for at least three clock edges and released away from an active edge. No stale response follows a reset. Register x0 is always zero. The initial contents of x1 through x31 are unspecified. Programs initialize registers before use. Inactive payloads are ignored. Request controls and all required fields must be known at each transfer.

#### Instruction contract

Use the standard uncompressed 32-bit RISC-V integer instruction encodings with little-endian memory. The exercised profile comprises the following 38 operations.

| Group | Required instructions |
| --- | --- |
| Upper immediate | LUI, AUIPC |
| Immediate ALU | ADDI, SLTI, SLTIU, XORI, ORI, ANDI, SLLI, SRLI, SRAI |
| Register ALU | ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND |
| Control flow | JAL, JALR, BEQ, BNE, BLT, BGE, BLTU, BGEU |
| Data access | LB, LH, LW, LBU, LHU, SB, SH, SW |
| Ordering | FENCE |

Integer results wrap to 32 bits. Use the low five shift-count bits. Sign-extend ordinary I, S, B and J immediates, including the immediate of SLTIU before unsigned comparison. Jumps link PC+4, branch and JAL displacements are relative to the current instruction. JALR adds the signed immediate to the original rs1 and clears bit zero, including when rd equals rs1. A load to x0 still performs the memory read. FENCE preserves data ordering and causes no transfer of its own. The test environment is single-core, with no self-modifying code. Instruction targets are four-byte aligned after JALR bit clearing. Data accesses are naturally aligned. No misaligned accesses, invalid encodings, ECALL, EBREAK, CSR instructions, traps, interrupts, privileged mode or extensions are exercised.

#### Transfer rules

- Instruction fetch is a same-cycle read. Present a word address and assert `imem_req` independently of instruction data and acknowledgement. The environment returns `imem_ack` with the instruction for that address before the sampling edge, or deasserts acknowledgement for a wait. Only an edge with both signals high transfers an instruction. If a fetch is still needed after a wait, retry it until accepted. Fetch may pause during data stalls. Speculative instruction reads and redirected fetches are allowed, but wrong-path instructions must never cause data transfers or architectural writes. Instruction data when unacknowledged is arbitrary.
- A data request starts with `dmem_cyc && dmem_stb`. Present the request before the slave's response and keep its fields stable through the sampling edge. When `dmem_stall=1`, hold the request active and unchanged until acceptance. The acceptance edge is `dmem_cyc && dmem_stb && !dmem_stall`. Exactly one request may be outstanding. Starting on the following cycle hold `dmem_cyc=1`, `dmem_stb=0` until and including the edge with `dmem_ack=1`. The next request is allowed on the cycle after acknowledgement. Both reads and writes receive an acknowledgement. Data request validity and fields must not depend combinationally on data response inputs. No unrequested or duplicated access, prefetch, combined store or reordering is allowed on the data bus.
- For an effective address A the byte lane index is A modulo 4. Set `dmem_sel` to 1 shifted by that index for bytes, 3 shifted by the index for halfwords, and 15 for words. Store the low 8, 16 or 32 bits of rs2 shifted left by eight times the lane index. Unselected store lanes are ignored. Load from the selected bytes of the returned word and extend as specified by the opcode.
- Instruction responses and data waits are independent. When a request stays asserted, there are at most three consecutive missing instruction acknowledgements and at most three data stall cycles before acceptance. Data acknowledgement arrives 1 to 4 cycles after acceptance. In the fast mode every fetch succeeds, data stall is zero and data acknowledgement arrives one cycle after acceptance.

#### Timing and scoring checks

Issue the first instruction request at address zero within ten rising edges following reset release. In the no-wait throughput test, 194 consecutive integer operations, including dependent operations, are followed by a word store. The store must be accepted by rising edge 204 inclusive, counting the first edge following reset release as 1. Other programs may contain branches, back-to-back memory operations, load-use dependencies, resets during active transfers and randomized stalls. For N dynamic instructions through the last signature store, the total bound is 24N+48 cycles including a post-completion observation interval. Programs end with an infinite JAL x0,0 loop. No explicit halt port is needed. The checker compares every data transfer against sequential execution and tests for extra accesses after completion. The physical clock target is defined by timing.sdc independently of the functional simulation clock.


## 补充验收条件

保留原功能、结构、几何和时序要求。另按以下 SDC 对同一 RTL 重新综合，并通过映射后仿真和 SS 时序检查。

```tcl
set_units -time ns -capacitance fF
create_clock -name core -period 1.200000000 [get_ports clk]
set_input_delay -max 0.050 -clock core [get_ports {rst_n imem_ack imem_data dmem_stall dmem_ack dmem_rdata}]
set_input_delay -min 0.0 -clock core [get_ports {rst_n imem_ack imem_data dmem_stall dmem_ack dmem_rdata}]
set_output_delay -max 0.050 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.020 [get_ports {rst_n imem_ack imem_data dmem_stall dmem_ack dmem_rdata}]
set_clock_transition 0.01 [get_clocks core]
set_load 2.0 [all_outputs]

```


所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
