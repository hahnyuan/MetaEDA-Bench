`timescale 1ns/1ps
`default_nettype none

module testbench;
    reg clk = 0;
    reg rst_n = 0;
    reg in_valid = 0, in_clear = 0, in_last = 0, out_ready = 0;
    reg [47:0] in_a = 0, in_b = 0;
    wire in_ready, out_valid;
    wire [447:0] out_c;

    tensor_mac dut (
        .clk(clk), .rst_n(rst_n),
        .in_valid(in_valid), .in_ready(in_ready), .in_clear(in_clear),
        .in_last(in_last), .in_a(in_a), .in_b(in_b),
        .out_valid(out_valid), .out_ready(out_ready), .out_c(out_c)
    );

    always #5 clk = !clk;
    initial begin
        #200000;
        $fatal(1, "tensor_mac watchdog");
    end

    // Absolute matrix state at the input boundary. This model updates all
    // sixteen integers immediately. It never simulates data moving between cells.
    integer sum [0:15];
    function automatic integer decode(input [11:0] bits);
        begin
            decode = bits;
            if (bits[11]) decode = decode - 4096;
        end
    endfunction

    integer cycles = 0, accepts = 0, requests = 0, returns = 0, dropped = 0;
    integer stalls = 0, wraps_up = 0, wraps_down = 0, resets = 0;
    integer run_length = 0, longest_run = 0;
    reg [447:0] snapshot;
    task automatic apply_product;
        integer row, col, pos, val, left, right;
        begin
            accepts = accepts + 1;
            for (row = 0; row < 4; row = row+1) begin
                left = decode(in_a[12*row +: 12]);
                for (col = 0; col < 4; col = col+1) begin
                    right = decode(in_b[12*col +: 12]);
                    pos = 4*row + col;
                    val = left * right;
                    if (!in_clear) val = val + sum[pos];
                    if (val >= 134217728) begin
                        val = val - 268435456;
                        wraps_up = wraps_up + 1;
                    end else if (val < -134217728) begin
                        val = val + 268435456;
                        wraps_down = wraps_down + 1;
                    end
                    sum[pos] = val;
                    snapshot[28*pos +: 28] = val[27:0];
                end
            end
        end
    endtask

    // The circular calendar schedules a completed matrix six advances
    // after acceptance. The old output position is reused on each advance.
    integer head = 0;
    reg [6:0] pending = 0;
    reg [447:0] due [0:6];
    reg blocked = 0;
    task automatic check_bus(input after_edge);
        integer pos;
        reg expected_ready;
        reg [447:0] matrix;
        begin
            expected_ready = rst_n && (!pending[head] || out_ready);
            if (in_ready !== expected_ready || out_valid !== pending[head])
                $fatal(1, "edge=%0d post=%b ready/valid got=%b%b expected=%b%b",
                       cycles, after_edge, in_ready, out_valid, expected_ready, pending[head]);
            if (pending[head]) begin
                matrix = due[head];
                if (out_c !== matrix) begin
                    for (pos = 0; pos < 16; pos = pos+1)
                        if (out_c[28*pos +: 28] !== matrix[28*pos +: 28])
                            $fatal(1, "edge=%0d post=%b C[%0d,%0d] got=%h expected=%h",
                                   cycles, after_edge, pos/4, pos%4,
                                   out_c[28*pos +: 28], matrix[28*pos +: 28]);
                end
            end
        end
    endtask

    task automatic tick(input reset_n, input sink, input offer, input restart,
                        input mark, input [47:0] a, input [47:0] b);
        reg advance, retire;
        integer pos;
        begin
            @(negedge clk);
            cycles = cycles + 1;
            rst_n = reset_n;
            out_ready = sink;
            // A blocked offer has priority until it transfers or is canceled.
            if (!blocked || !reset_n) begin
                in_valid = offer;
                in_clear = restart;
                in_last = mark;
                in_a = a;
                in_b = b;
            end
            #4;
            check_bus(0);
            advance = in_ready;
            retire = rst_n && out_valid && out_ready;
            blocked = rst_n && in_valid && !in_ready;
            @(posedge clk);
            if (retire) begin
                returns = returns + 1;
                run_length = run_length + 1;
                if (run_length > longest_run) longest_run = run_length;
            end else run_length = 0;
            if (!rst_n) begin
                resets = resets + 1;
                for (pos = 0; pos < 16; pos = pos+1) sum[pos] = 0;
                for (pos = 0; pos < 7; pos = pos+1) dropped = dropped + pending[pos];
                head = 0;
                pending = 0;
            end else if (advance) begin
                pending[head] = in_valid && in_last;
                if (in_valid) begin
                    apply_product();
                    if (in_last) begin
                        due[head] = snapshot;
                        requests = requests + 1;
                    end
                end
                head = (head + 1) % 7;
            end else stalls = stalls + 1;
            #1;
            check_bus(1);
        end
    endtask

    task automatic drain;
        begin
            repeat (16) tick(1,1,0,1,1,48'hfedcba987654,48'h0123456789ab);
            if (pending !== 0 || blocked || returns + dropped != requests)
                $fatal(1, "accounting failure at edge %0d", cycles);
        end
    endtask

    // Deterministic streams across simulators. A stall preserves the data
    // offer while the sink and synchronous reset remain independently driven.
    function automatic [31:0] scramble(input [31:0] arg);
        reg [31:0] x;
        begin
            x = arg ^ (arg << 13);
            x = x ^ (x >> 17);
            scramble = x ^ (x << 5);
        end
    endfunction

    task automatic stream(input integer length, input [31:0] seed, input burst);
        reg [31:0] ctrl, r0, r1, r2;
        reg offer, restart, mark, sink, reset_n;
        integer k;
        begin
            ctrl = seed;
            for (k = 0; k < length; k = k+1) begin
                r0 = scramble(ctrl);
                r1 = scramble(r0);
                r2 = scramble(r1);
                ctrl = scramble(r2);
                offer = burst || ctrl[2:0] != 0;
                restart = ctrl[6:3] == 0;
                mark = burst || ctrl[8:7] != 0;
                sink = burst || ctrl[10:9] != 0;
                reset_n = burst || ctrl[18:11] != 0;
                tick(reset_n, sink, offer, restart, mark, {r0,r1[15:0]}, {r1[31:16],r2});
            end
            drain();
        end
    endtask

    integer k, i, j, file_out;
    reg [47:0] left, right;
    initial begin
        // The initial rising edge samples reset. Explicitly check its result.
        @(posedge clk);
        #1;
        check_bus(1);
        tick(0,1,1,1,1,48'hffffffffffff,48'h123456789abc);

        // The two-term matrix example in the specification, including a bubble.
        tick(1,0,1,1,0,48'h003000ffe001,48'hff9006005ffc);
        tick(1,0,0,1,1,48'hffffffffffff,48'hffffffffffff);
        tick(1,0,1,0,1,48'h001fff000002,48'h006004000003);
        if (snapshot !== 448'hffffff10000016000000fffffff7ffffffaffffffc0000000ffffffd000000effffff4ffffff600000080000005000000e00000050000002)
            $fatal(1, "known answer mismatch in scoreboard");
        // A marked result remains immutable while later work changes the sum.
        tick(1,0,1,0,1,{4{12'hfff}},{4{12'h001}});
        tick(1,0,1,1,1,{4{12'h800}},{4{12'h800}});
        repeat (17) tick(1,0,1,1,1,48'h7ff800001fff,48'h001000fff800);
        drain();

        // One nonzero product at each of the sixteen packed locations.
        for (i = 0; i < 4; i = i+1)
            for (j = 0; j < 4; j = j+1) begin
                left = 0;
                right = 0;
                left[i*12 +: 12] = 12'h800 + i;
                right[j*12 +: 12] = 12'h7ff - j;
                tick(1,1,1,1,1,left,right);
            end
        drain();

        // Respect the signed limits and both directions of modular wrap.
        for (k = 0; k < 99; k = k+1)
            tick(1,1,1,k==0,1,{4{12'h800}},48'h7ff8007ff800);
        tick(1,1,1,1,1,0,0);
        drain();

        // Cancel each occupancy including a full pipeline with a stalled item.
        for (i = 1; i <= 7; i = i+1) begin
            for (j = 0; j < i; j = j+1)
                tick(1,1,1,0,1,48'h123456789abc+j,48'hfabcde024680-j);
            if (i == 7) repeat (4) tick(1,0,1,0,1,1,1);
            tick(0,i[0],i[1],i[2],1,48'h123123123123,48'h456456456456);
            tick(1,1,1,0,1,0,48'h888888888888);
            drain();
        end

        // Unmarked work, a restart without publication and a long idle gap.
        repeat (42) tick(1,1,1,0,0,48'hffffffffffff,48'h8000007fffff);
        tick(1,1,1,1,0,48'hffa0087ff800,48'h000009abcf12);
        repeat (31) tick(1,0,0,1,1,48'h500600700800,48'h001002003004);
        tick(1,0,1,0,1,48'hfff000fff000,48'h000fff000fff);
        drain();

        stream(128, 32'h23be903a, 1);
        stream(512, 32'he51af079, 0);
        if (wraps_up == 0 || wraps_down == 0 || stalls < 10 || longest_run < 128 ||
            dropped < 28 || returns + dropped != requests)
            $fatal(1, "insufficient directed coverage");
        $display("tensor_mac cycles=%0d accepts=%0d marked=%0d retired=%0d canceled=%0d stalls=%0d resets=%0d longest=%0d wraps=%0d/%0d",
                 cycles, accepts, requests, returns, dropped, stalls, resets,
                 longest_run, wraps_up, wraps_down);
        file_out = $fopen("result.txt", "w");
        if (file_out == 0) $fatal(1, "cannot create result.txt");
        $fwrite(file_out, "PASS");
        $fclose(file_out);
        $finish;
    end
endmodule

`default_nettype wire
