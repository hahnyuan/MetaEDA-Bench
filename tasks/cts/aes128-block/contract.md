# aes128-block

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

# AES-128 block encryption with ordered responses

The supplied netlist implements `aes128_block`. Submit only `solution.def`. Each request supplies a complete key, a plaintext block, and a tag. Return one ciphertext and the original tag in request order. Support two outstanding requests, changing keys, and a sink that can pause for any number of cycles. The internal architecture is open.

## Ports

| Port | Direction | Width | Meaning |
| --- | --- | ---: | --- |
| `clk` | input | 1 | Only clock, rising edge |
| `rst` | input | 1 | Active-high synchronous state reset, also inhibits handshakes |
| `in_valid` | input | 1 | Request offered |
| `in_ready` | output | 1 | Can accept a request on this edge |
| `in_key[127:0]` | input | 128 | AES-128 key |
| `in_block[127:0]` | input | 128 | Plaintext |
| `in_tag[7:0]` | input | 8 | Opaque request identifier, duplicates allowed |
| `out_valid` | output | 1 | Oldest response available |
| `out_ready` | input | 1 | Sink can accept the response |
| `out_block[127:0]` | output | 128 | Ciphertext |
| `out_tag[7:0]` | output | 8 | Corresponding identifier |

## Transfer rules

All edge numbers refer to values sampled immediately before the rising edge. The environment starts in reset for at least one rising edge. Whenever `rst=1`, drive `in_ready=0` and `out_valid=0` at that edge, including the first edge of reset. Reset wins over all traffic and cancels every outstanding request, including any stalled output. Discard key history for the latency rules. Internal data registers need no particular reset value. New requests may arrive on the first edge with `rst=0`.

On every non-reset edge, accept the input exactly when `in_valid && in_ready` and retire the output exactly when `out_valid && out_ready`. Let Q be the count of previously accepted requests with no retired response immediately before this edge. Initially Q is zero. The interface has exactly two credits.

```text
retire   = out_valid && out_ready
in_ready = (Q < 2) || retire
accept   = in_valid && in_ready
Q_next   = Q + accept - retire
```

With two outstanding requests, the sink can free a credit for reuse on the same edge. When Q is zero, `out_valid` must be zero even if an input is accepted. Only previously accepted requests may produce a response.

The source holds a blocked offer and its three payload fields stable until transfer or reset. It can change them immediately after acceptance, keep valid asserted across transfers, or drive arbitrary values when invalid. The sink can change `out_ready` each cycle. Present results without waiting for the sink. Once asserted, `out_valid`, the tag, and the ciphertext must remain valid and unchanged through the retirement edge unless reset intervenes. Output data and tag are ignored while invalid.

## Latency and throughput

Within each interval between resets, number requests from zero in acceptance order. For request i, let A[i] be its acceptance edge, P[i] the first edge on which its response is presented with `out_valid=1`, and T[i] its retirement edge. P[i] can precede T[i] when the sink is blocked.

The first response must satisfy `A[0] + 1 <= P[0] <= A[0] + 67`. For each subsequent request, B is 53 if all key bits match the immediately preceding accepted key, even across idle gaps. Otherwise B is 67. The bounds are inclusive.

```text
max(A[i]+1, T[i-1]+1) <= P[i]
P[i] <= max(T[i-1]+1, max(A[i], P[i-1]) + B)
```

These bounds permit earlier results and require progress behind a stalled response. For example, if two requests are accepted at edges 10 and 11 with equal keys, the first response appears at edge 77, and the sink is always ready, the second must appear by edge 130. If the first response instead stays blocked until retirement at edge 200, the second must appear at edge 201. The bound applies to presentation even if the sink pauses again. With continuous offers and an always-ready sink, successive responses must be at most 53 edges apart for equal keys and 67 for changed keys.

## Encryption

Compute the AES-128 forward cipher defined by [FIPS 197, sections 3 through 5](https://doi.org/10.6028/NIST.FIPS.197-upd1). Every key, plaintext, and tag bit pattern is legal. Each block is independent. There is no padding, chaining, IV, or error response. The following definitions give the complete byte conventions and transform.

* Number bytes from the most significant byte `[127:120]` through `[7:0]`. Byte `4*c+r` occupies state row r, column c for r and c from 0 through 3. Use the same order for ciphertext and round keys.
* Byte addition is XOR. Byte multiplication is polynomial multiplication modulo `x^8+x^4+x^3+x+1` with bit i representing the coefficient of `x^i`. For input byte b, form its multiplicative inverse v in this field, taking v=0 for b=0. With `ROL` an 8-bit circular left shift, `S(b) = v ^ ROL(v,1) ^ ROL(v,2) ^ ROL(v,3) ^ ROL(v,4) ^ 0x63`.
* Split the key into four consecutive 32-bit words W[0] through W[3], most significant word first. For j from 4 through 43 start with U=W[j-1]. When j is divisible by 4, rotate U left by one byte, apply S to each byte, then XOR the most significant byte with round constant j/4. Constants 1 through 10 are `01 02 04 08 10 20 40 80 1b 36` in hex. Set `W[j] = W[j-4] ^ U`. Round key k concatenates W[4*k] through W[4*k+3] in order.
* XOR plaintext with round key 0. For rounds 1 through 10, apply S to every byte, then rotate each state row r left by r columns, so new column c takes the byte from old column `(c+r) mod 4` of that row. In rounds 1 through 9 only, mix each column by the matrix below, treating the four bytes as a column vector from row 0 to row 3. Finish each round by XORing the corresponding round key. Return the state after round 10.

```text
02 03 01 01
01 02 03 01
01 01 02 03
03 01 01 02
```

For key `000102030405060708090a0b0c0d0e0f` and plaintext `00112233445566778899aabbccddeeff`, the ciphertext is `69c4e0d86a7b0430d8cdb78070b4c55a`.

## Acceptance

Match the port names, widths, transfer rules, ordering, deadlines, and all 128 ciphertext bits. Unknown or high-impedance handshake signals, invalid payload bits on valid responses, late or missing responses, extra responses, and stalled payload changes fail. The implementation clock and I/O timing constraints are in `timing.sdc`.


## 补充验收条件

保留原功能、结构、几何和时序要求。在最终物理实现上重新提取 RC。SS setup 增加 150 ps 时钟不确定度，FF hold 增加 2.5 ps 时钟不确定度，两者最差裕量均须非负，不允许在此检查中改动设计。

所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
