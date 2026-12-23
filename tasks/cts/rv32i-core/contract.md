# rv32i-core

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

保留原功能、结构、几何和时序要求。原时序约束作为本题的唯一时序验收条件。

所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
