`timescale 1ns/1ps
module testbench;
    reg clk = 0;
    reg rst_n = 0;
    reg in_valid = 0, in_decode = 0, out_ready = 0;
    reg [7:0] in_data = 0;
    wire in_ready, out_valid, out_last, out_fail;
    wire [2:0] out_errors;
    wire [7:0] out_data;
    rs_codec dut (
        .clk(clk), .rst_n(rst_n), .in_valid(in_valid), .in_ready(in_ready),
        .in_decode(in_decode), .in_data(in_data), .out_valid(out_valid),
        .out_ready(out_ready), .out_data(out_data), .out_last(out_last),
        .out_errors(out_errors), .out_fail(out_fail)
    );
    always #5 clk = ~clk;
    integer cycles = 0;
    always @(posedge clk) begin
        cycles = cycles + 1;
        if (cycles > 180000) $fatal(1, "global watchdog");
    end

    // Independent field model. Each column is a symbol's contribution to
    // all eight parity checks, in transmission order.
    reg [7:0] power2 [0:509];
    integer idx [0:255];
    reg [7:0] h [0:7][0:63];
    reg [7:0] mat [0:7][0:8];
    reg [7:0] symbol_in [0:63];
    reg [7:0] expect_data [0:63];
    reg [2:0] expect_errors;
    reg expect_fail;

    function automatic [7:0] mul(input [7:0] a, input [7:0] b);
        if (a == 0 || b == 0) mul = 0;
        else mul = power2[idx[a] + idx[b]];
    endfunction

    task automatic init_field;
        integer i, r, x;
        begin
            x = 1;
            for (i = 0; i < 510; i = i + 1) begin
                power2[i] = x;
                if (i < 255) idx[x] = i;
                x = x << 1;
                if (x & 256) x = x ^ 285;
            end
            for (r = 0; r < 8; r = r + 1)
                for (i = 0; i < 64; i = i + 1)
                    h[r][i] = power2[(r * (63-i)) % 255];
        end
    endtask

    // Gauss-Jordan on the n-by-(n+1) augmented matrix in GF(256).
    task automatic eliminate(input integer n, output reg ok);
        integer p, r, c, q;
        reg [7:0] a;
        begin
            ok = 1;
            for (p = 0; p < n && ok; p = p + 1) begin
                q = p;
                while (q < n && mat[q][p] == 0) q = q + 1;
                if (q == n) ok = 0;
                else begin
                    for (c = p; c <= n; c = c + 1) begin
                        a = mat[q][c];
                        mat[q][c] = mat[p][c];
                        mat[p][c] = a;
                    end
                    a = power2[255 - idx[mat[p][p]]];
                    for (c = p; c <= n; c = c + 1)
                        mat[p][c] = mul(mat[p][c], a);
                    for (r = 0; r < n; r = r + 1) if (r != p) begin
                        a = mat[r][p];
                        for (c = p; c <= n; c = c + 1)
                            mat[r][c] = mat[r][c] ^ mul(a, mat[p][c]);
                    end
                end
            end
        end
    endtask

    // Solve all parity coordinates at once. No encoder recurrence is used.
    task automatic encode;
        integer r, i;
        reg ok;
        begin
            for (r = 0; r < 8; r = r + 1) begin
                mat[r][8] = 0;
                for (i = 0; i < 56; i = i + 1)
                    mat[r][8] = mat[r][8] ^ mul(h[r][i], symbol_in[i]);
                for (i = 0; i < 8; i = i + 1)
                    mat[r][i] = h[r][56+i];
            end
            eliminate(8, ok);
            if (!ok) $fatal(1, "singular parity matrix");
            for (i = 0; i < 8; i = i + 1) symbol_in[56+i] = mat[i][8];
            for (i = 0; i < 64; i = i + 1) expect_data[i] = symbol_in[i];
            expect_errors = 0;
            expect_fail = 0;
        end
    endtask

    // For each possible nonzero distance d, solve the linear recurrence
    // for the first 2*d syndromes. Evaluate its monic polynomial at every
    // column, solve for d magnitudes, and verify all eight parity checks.
    task automatic decode;
        integer i, j, d, r, nr;
        integer loc [0:3];
        reg [7:0] s [0:7];
        reg ok;
        reg [7:0] v;
        begin
            for (i = 0; i < 64; i = i + 1) expect_data[i] = symbol_in[i];
            expect_fail = 0;
            expect_errors = 0;
            for (r = 0; r < 8; r = r + 1) begin
                s[r] = 0;
                for (i = 0; i < 64; i = i + 1)
                    s[r] = s[r] ^ mul(h[r][i], symbol_in[i]);
                if (s[r] != 0) expect_fail = 1;
            end
            for (d = 1; d <= 4 && expect_fail; d = d + 1) begin
                for (r = 0; r < d; r = r + 1)
                    for (j = 0; j <= d; j = j + 1)
                        mat[r][j] = s[r+j];
                eliminate(d, ok);
                if (ok) begin
                    nr = 0;
                    for (i = 0; i < 64; i = i + 1) begin
                        v = 1;
                        for (j = d-1; j >= 0; j = j - 1)
                            v = mul(v, h[1][i]) ^ mat[j][d];
                        if (v == 0) begin
                            loc[nr] = i;
                            nr = nr + 1;
                        end
                    end
                    ok = (nr == d);
                end
                if (ok) begin
                    for (r = 0; r < d; r = r + 1) begin
                        for (j = 0; j < d; j = j + 1)
                            mat[r][j] = h[r][loc[j]];
                        mat[r][d] = s[r];
                    end
                    eliminate(d, ok);
                    for (j = 0; j < d; j = j + 1)
                        if (mat[j][d] == 0) ok = 0;
                    for (r = 0; r < 8; r = r + 1) begin
                        v = s[r];
                        for (j = 0; j < d; j = j + 1)
                            v = v ^ mul(h[r][loc[j]], mat[j][d]);
                        if (v != 0) ok = 0;
                    end
                    if (ok) begin
                        expect_fail = 0;
                        expect_errors = d;
                        for (j = 0; j < d; j = j + 1)
                            expect_data[loc[j]] = symbol_in[loc[j]] ^ mat[j][d];
                    end
                end
            end
        end
    endtask
    integer blocks = 0, encodes = 0, failures = 0, fixes = 0;
    integer stalls = 0, gaps = 0;
    reg [31:0] rng;
    reg [31:0] io_rng;
    function automatic [31:0] advance(input [31:0] a);
        reg [31:0] b;
        begin
            b = a ^ (a << 13);
            b = b ^ (b >> 17);
            advance = b ^ (b << 5);
        end
    endfunction

    // Change signals on the falling edge and check them one ns before
    // the rising edge. Each cycle's obligations are checked before advancing.
    task automatic drive(input reg v, input reg mode, input [7:0] data, input reg take);
        begin
            @(negedge clk);
            rst_n = 1;
            in_valid = v;
            in_decode = mode;
            in_data = data;
            out_ready = take;
            #4;
            if ((^{in_ready, out_valid}) === 1'bx)
                $fatal(1, "unknown handshake at cycle %0d", cycles);
        end
    endtask
    task automatic reset_dut;
        begin
            @(negedge clk);
            rst_n = 0;
            in_valid = 1;
            in_decode = 0;
            in_data = 8'hd1;
            out_ready = 1;
            @(negedge clk);
            #4;
            if (out_valid !== 0) $fatal(1, "reset did not flush output");
        end
    endtask
    task automatic idle;
        begin
            io_rng = advance(io_rng);
            drive(0, io_rng[0], io_rng[8:1], io_rng[9]);
            if (!in_ready || out_valid) $fatal(1, "idle protocol at %0d", cycles);
        end
    endtask

    task automatic send(input reg mode, input integer count, input reg bubbles);
        integer i, gap;
        begin
            for (i = 0; i < count; i = i + 1) begin
                io_rng = advance(io_rng);
                gap = (bubbles && io_rng[9:8] == 0) ? (1 + io_rng[11:10]) : 0;
                repeat (gap) begin
                    idle();
                    gaps = gaps + 1;
                end
                // Mode on non-initial transfers carries unrelated bits.
                drive(1, i == 0 ? mode : io_rng[19], symbol_in[i], io_rng[21]);
                if (!in_ready || out_valid)
                    $fatal(1, "RX protocol block %0d byte %0d", blocks, i);
            end
        end
    endtask

    // If prefetch is set, also present the next request's first input
    // throughout output stalls. The caller sends that byte immediately next.
    task automatic drain(input reg mode, input reg random_stalls,
                         input reg prefetch, input integer abort_at);
        integer pos, count, wait_cycles, repeats;
        reg first_seen, take;
        begin : drain_body
            count = mode ? 56 : 64;
            pos = 0;
            wait_cycles = 0;
            repeats = 0;
            first_seen = 0;
            while (pos < count) begin
                io_rng = advance(io_rng);
                take = 1;
                if (random_stalls) begin
                    take = (io_rng[2:1] != 0) || (repeats >= 5);
                    if ((pos == 0 || pos == 55 || pos == 56 || pos == count-1)
                             && repeats < 3) take = 0;
                end
                if (pos == abort_at) take = 0;
                drive(prefetch, prefetch ? 1'b0 : io_rng[4],
                      prefetch ? 8'b0 : io_rng[31:24], take);
                if (in_ready) $fatal(1, "premature ready block %0d byte %0d", blocks, pos);
                if (!first_seen) begin
                    wait_cycles = wait_cycles + 1;
                    if (wait_cycles > (mode ? 96 : 8))
                        $fatal(1, "first output late block %0d", blocks);
                end
                if (out_valid) begin
                    first_seen = 1;
                    if ({out_fail,out_errors,out_last,out_data} !==
                        {expect_fail,expect_errors,(pos == count-1),expect_data[pos]})
                        $fatal(1, "block %0d byte %0d got %b/%d/%b/%h want %b/%d/%b/%h",
                               blocks,pos,out_fail,out_errors,out_last,out_data,
                               expect_fail,expect_errors,pos == count-1,expect_data[pos]);
                    if (take) begin
                        pos = pos + 1;
                        repeats = 0;
                    end else begin
                        stalls = stalls + 1;
                        repeats = repeats + 1;
                        if (pos == abort_at && repeats == 4) disable drain_body;
                    end
                end else if (first_seen) $fatal(1, "bubble during output block %0d", blocks);
            end
            blocks = blocks + 1;
            if (!mode) encodes = encodes + 1;
            if (expect_fail) failures = failures + 1;
            if (expect_errors != 0) fixes = fixes + 1;
        end
    endtask

    // Discard a received block while work may still be in flight. Early
    // completion is legal, so hold ready low and check any offered byte.
    task automatic cancel_decode(input integer elapsed);
        reg offered;
        begin
            decode();
            send(1, 64, 0);
            offered = 0;
            repeat (elapsed) begin
                drive(0, 0, 8'h0, 0);
                if (in_ready || (offered && !out_valid))
                    $fatal(1, "handshake before reset at %0d", cycles);
                if (out_valid) begin
                    offered = 1;
                    if ({out_fail,out_errors,out_last,out_data} !==
                        {expect_fail,expect_errors,1'b0,expect_data[0]})
                        $fatal(1, "invalid first byte before reset at %0d", cycles);
                end
            end
            @(negedge clk);
            rst_n = 0;
            in_valid = 1;
            in_data = 8'hf0;
            out_ready = 1;
        end
    endtask

    task automatic transact(input reg mode, input reg bubbles, input reg backpressure);
        begin
            if (mode) decode();
            send(mode, mode ? 64 : 56, bubbles);
            drain(mode, backpressure, 0, -1);
        end
    endtask

    task automatic prepare(input integer pattern);
        integer i;
        begin
            for (i = 0; i < 56; i = i + 1) begin
                rng = advance(rng);
                case (pattern)
                    0: symbol_in[i] = 0;
                    1: symbol_in[i] = i;
                    2: symbol_in[i] = 255;
                    3: symbol_in[i] = (i == 55);
                    default: symbol_in[i] = rng[15:8];
                endcase
            end
            encode();
        end
    endtask

    task automatic corrupt(input integer n);
        integer j, p;
        reg [63:0] seen;
        reg [7:0] change;
        begin
            seen = 0;
            for (j = 0; j < n; j = j + 1) begin
                rng = advance(rng);
                p = rng[5:0];
                while (seen[p]) p = (p + 1) % 64;
                seen[p] = 1;
                change = rng[22:15] == 0 ? 8'd1 : rng[22:15];
                symbol_in[p] = symbol_in[p] ^ change;
            end
        end
    endtask

    integer i, n, fd;
    initial begin
        init_field();
        rng = 1683768049;
        io_rng = 135704209;
        reset_dut();
        repeat (3) idle();

        prepare(1);
        if ({symbol_in[56], symbol_in[57], symbol_in[58], symbol_in[59],
             symbol_in[60], symbol_in[61], symbol_in[62], symbol_in[63]}
            !== 64'h0c07139ee7696a62) $fatal(1, "parity oracle failed known answer");
        transact(0, 0, 0);
        transact(1, 0, 0);
        symbol_in[0] = 8'hd5;
        transact(1, 0, 0);
        symbol_in[63] = symbol_in[63] ^ 8'hd5;
        transact(1, 1, 1);
        symbol_in[55] = symbol_in[55] ^ 8'ha3;
        transact(1, 0, 1);
        symbol_in[56] = symbol_in[56] ^ 8'ha3;
        transact(1, 1, 1);
        corrupt(7);
        transact(1, 1, 1);
        prepare(2);
        transact(0, 1, 1);
        // Four parity-only errors. A next-block request waits across stalls.
        for (i = 60; i < 64; i = i + 1) symbol_in[i] = symbol_in[i] ^ 8'hff;
        decode();
        send(1, 64, 0);
        drain(1, 1, 1, -1);
        prepare(0);
        transact(0, 0, 1);
        transact(1, 0, 1);

        // Distance five from zero yet distance four from a nonzero codeword.
        prepare(3);
        symbol_in[55] = 0;
        for (i = 61; i < 64; i = i + 1) symbol_in[i] = 0;
        transact(1, 1, 1);
        if (expect_fail || expect_errors != 4) $fatal(1, "distance oracle");
        prepare(4);
        send(0, 55, 1);
        reset_dut();
        transact(0, 0, 0);
        send(1, 63, 0);
        reset_dut();
        corrupt(3);
        cancel_decode(5);
        cancel_decode(37);
        cancel_decode(75);
        decode();
        send(1, 64, 1);
        drain(1, 0, 0, 0);
        reset_dut();
        prepare(4);
        send(0, 56, 0);
        drain(0, 1, 0, 62);
        reset_dut();
        transact(0, 0, 0);
        for (i = 0; i < 10; i = i + 1) begin
            prepare(4);
            if (i % 3 == 0) transact(0, 1, 1);
            corrupt(i);
            transact(1, i[0], i[1]);
        end

        repeat (100) idle();
        $display("blocks=%0d encodes=%0d corrected=%0d rejected=%0d stalls=%0d gaps=%0d cycles=%0d",
                 blocks, encodes, fixes, failures, stalls, gaps, cycles);
        fd = $fopen("result.txt","w");
        if (!fd) $fatal(1, "cannot write result");
        $fwrite(fd,"PASS");
        $fclose(fd);
        $finish;
    end
endmodule
