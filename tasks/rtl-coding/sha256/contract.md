# sha256

在 solution.v 中提交单个自包含 SystemVerilog 可综合实现。支持子模块。禁止 DW/CW、外部 IP、宏、include、仿真系统任务和测试平台层次引用。允许 $signed、$unsigned、$clog2。通过标准包括独立功能和协议仿真、Genus high effort 综合、SS setup 裕量非负以及综合后门级功能回放。允许工具 retiming。

唯一时钟与时序约束见 timing.sdc。通过 ./check.sh 获得反馈。独立终验使用冻结的额外场景，提交不得依赖测试平台内部信息。

## 功能契约

## SHA-256 single-block compression

Use top module `sha256` with the six ports below. The operation consumes one 512-bit block, always starts from the SHA-256 initial hash value, and produces a 256-bit result. No external state or memory is available.

| Port | Direction | Width | Meaning |
| --- | --- | ---: | --- |
| `clk` | input | 1 | Sole clock, rising edge |
| `rst_n` | input | 1 | Active-low asynchronous reset |
| `start` | input | 1 | Capture a new block on this edge |
| `data_in[511:0]` | input | 512 | Big-endian block |
| `hash_out[255:0]` | output | 256 | Most recently completed result, big-endian |
| `valid` | output | 1 | One-cycle completion pulse |

### Timing and precedence

1. Asserting `rst_n=0` asynchronously clears both outputs to zero and cancels the pending request. Reset dominates all inputs while low. The environment holds reset through at least one rising edge and releases it away from rising edges. The first rising edge after release may start a request.
2. On every rising edge with `rst_n=1` and `start=1`, capture `data_in` and start a fresh operation. This replaces any pending request, even if that request would have completed on the same edge. Restart suppresses the old result and sets `valid=0`. Consecutive high samples restart on each edge.
3. For a request at rising edge *t*, if reset remains inactive and `start=0` on edges *t+1* through *t+64*, the result must appear immediately after edge *t+64* with `valid=1`. The next operation may start at *t+65* without an idle bubble. There is no backpressure. `data_in` may change arbitrarily when `start=0`.
4. On all non-completion edges `valid=0`. Between completions `hash_out` holds the last completed result, including while a new request runs or is restarted. It holds zero from reset until the first completion. Both outputs must be known and stable between rising edges, except for asynchronous reset.

### Bit-exact result

Apply [FIPS 180-4](https://nvlpubs.nist.gov/nistpubs/FIPS/NIST.FIPS.180-4.pdf) §§4.1.2, 4.2.2, 5.3.3, 6.2.2 for exactly one compression block with feed-forward. Every 512-bit pattern is accepted. The caller supplies any required message padding. Do not insert or validate padding, append another block, or chain successive requests.

All words are 32 bits. All additions wrap modulo 2^32. Let `R(x,n)` rotate x right by n bits, `>>` be logical right shift, `^` XOR, `~` bitwise complement, and `&` AND. Use the following initial words H[0] through H[7], in hexadecimal order.

```text
6a09e667 bb67ae85 3c6ef372 a54ff53a 510e527f 9b05688c 1f83d9ab 5be0cd19
```

Read `W[0]` from `data_in[511:480]` down to `W[15]` from `data_in[31:0]`. For i = 16 through 63, use

```text
s0(x) = R(x,7)  ^ R(x,18) ^ (x >> 3)
s1(x) = R(x,17) ^ R(x,19) ^ (x >> 10)
W[i] = W[i-16] + s0(W[i-15]) + W[i-7] + s1(W[i-2])
```

Initialize (a,b,c,d,e,f,g,h) to H[0..7]. For i = 0 through 63 the mathematical round is

```text
T1 = h + (R(e,6) ^ R(e,11) ^ R(e,25)) + ((e & f) ^ (~e & g)) + K[i] + W[i]
T2 = (R(a,2) ^ R(a,13) ^ R(a,22)) + ((a & b) ^ (a & c) ^ (b & c))
(a,b,c,d,e,f,g,h) := (T1+T2, a, b, c, d+T1, e, f, g)
```

K[0..63] in hexadecimal order, row by row, are

```text
428a2f98 71374491 b5c0fbcf e9b5dba5 3956c25b 59f111f1 923f82a4 ab1c5ed5
d807aa98 12835b01 243185be 550c7dc3 72be5d74 80deb1fe 9bdc06a7 c19bf174
e49b69c1 efbe4786 0fc19dc6 240ca1cc 2de92c6f 4a7484aa 5cb0a9dc 76f988da
983e5152 a831c66d b00327c8 bf597fc7 c6e00bf3 d5a79147 06ca6351 14292967
27b70a85 2e1b2138 4d2c6dfc 53380d13 650a7354 766a0abb 81c2c92e 92722c85
a2bfe8a1 a81a664b c24b8b70 c76c51a3 d192e819 d6990624 f40e3585 106aa070
19a4c116 1e376c08 2748774c 34b0bcb5 391c0cb3 4ed8aa4a 5b9cca4f 682e6ff3
748f82ee 78a5636f 84c87814 8cc70208 90befffa a4506ceb bef9a3f7 c67178f2
```

After 64 rounds, add each final working word to the corresponding original H word independently. Pack H[0]+a in `hash_out[255:224]` down to H[7]+h in `hash_out[31:0]`. Internal organization is open provided the interface, timing, and function hold.

### Checks

The padded ASCII message `abc` has first word `61626380`, last word `00000018`, and fourteen zero words between. Its expected digest is `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad`.

The evaluator checks known answers, arbitrary blocks, exact latency, cancellation at different edges, output retention, and consecutive transactions. Missing, early, extra, or unknown outputs fail. The supplied `timing.sdc` sets the implementation clock budget.


## 补充验收条件

保留原功能、结构、几何和时序要求。另按以下 SDC 对同一 RTL 重新综合，并通过映射后仿真和 SS 时序检查。

```tcl
set_units -time ns -capacitance fF
create_clock -name core -period 1.200000000 [get_ports clk]
set_input_delay -max 0.050 -clock core [get_ports {rst_n start data_in}]
set_input_delay -min 0.0 -clock core [get_ports {rst_n start data_in}]
set_output_delay -max 0.050 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.020 [get_ports {rst_n start data_in}]
set_clock_transition 0.01 [get_clocks core]
set_load 2.0 [all_outputs]

```


所有适用条件均通过后按本阶段公式计分，任一硬门槛失败计零。公开检查使用公开测试，独立终验还会使用未公开的输入。
