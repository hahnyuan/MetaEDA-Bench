`timescale 1ns/1ps
module testbench;
    reg clk, rst, read, write, flush, mem_ready;
    reg [5:0] index;
    reg [21:0] tag;
    wire stall, refill, update, mem_read, mem_write;
    wire [4:0] observed = {stall, refill, update, mem_read, mem_write};
    cache_controller dut (
        .clk(clk), .rst(rst), .index(index), .tag(tag),
        .read(read), .write(write), .flush(flush),
        .stall(stall), .refill(refill), .update(update),
        .mem_ready(mem_ready), .mem_read(mem_read), .mem_write(mem_write)
    );

    // The model tracks only the externally visible resident address set.
    // Each generated transaction checks its initiating edge, all outstanding
    // cycles and its completion. Input changes occur away from the sample edge.
    localparam [2:0] IDLE = 3'b000, WR = 3'b001, RD = 3'b010, FLUSH = 3'b100;
    reg [63:0] valid_mask;
    reg [21:0] resident [0:63];
    reg [4:0] previous;
    integer cycles, read_hits, read_misses, write_hits, write_misses;
    integer invalidations, cancellations, waits, simultaneous;
    integer i, b, fd;
    reg [31:0] seed;
    reg [21:0] addr_tag;

    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    initial begin
        #1500000;
        $fatal(1, "Cache test timed out");
    end

    task automatic check_bus(input [4:0] expected, input integer between_edges);
        begin
            if (observed !== expected)
                $fatal(1, "cycle=%0d between_edges=%0d rst=%b op(FRW)=%b index=%0d tag=%h ready=%b expected(SRUrdwr)=%b actual=%b",
                    cycles, between_edges, rst, {flush, read, write}, index, tag,
                    mem_ready, expected, observed);
        end
    endtask

    task automatic tick(input reset_now, input [2:0] op, input [5:0] line,
                        input [21:0] key, input ready, input [4:0] expected);
        begin
            if (cycles != 0) @(negedge clk);
            rst = reset_now;
            {flush, read, write} = op;
            index = line;
            tag = key;
            mem_ready = ready;
            #2;
            if (cycles != 0) check_bus(previous, 1);
            @(posedge clk);
            #2;
            cycles = cycles + 1;
            check_bus(expected, 0);
            previous = expected;
        end
    endtask

    task automatic reset_all(input [2:0] op, input [5:0] line, input [21:0] key,
                             input ready);
        begin
            tick(1, op, line, key, ready, 5'b00000);
            valid_mask = 0;
        end
    endtask

    task automatic rand_step;
        begin
            seed = seed ^ (seed << 13);
            seed = seed ^ (seed >> 17);
            seed = seed ^ (seed << 5);
        end
    endtask

    // Wait cycles may carry unrelated commands. Only the original index/tag
    // and the eventual ready response participate in the transaction.
    task automatic access_line(input [2:0] op, input [5:0] line, input [21:0] key,
                               input ready_at_start, input integer delay_cycles,
                               input cancel);
        reg match, load;
        integer j;
        begin
            if (stall !== 1'b0) $fatal(1, "Transaction issued while busy");
            match = valid_mask[line] && (resident[line] == key);
            load = op[1];
            if (op[2]) begin
                tick(0, op, line, key, ready_at_start, 5'b00000);
                valid_mask = 0;
                invalidations = invalidations + 1;
            end else if (op == IDLE || (load && match)) begin
                tick(0, op, line, key, ready_at_start, 5'b00000);
                if (load) read_hits = read_hits + 1;
            end else begin
                if (load) read_misses = read_misses + 1;
                else if (match) write_hits = write_hits + 1;
                else write_misses = write_misses + 1;
                tick(0, op, line, key, ready_at_start,
                     load ? 5'b10010 : (match ? 5'b10101 : 5'b10001));
                for (j = 0; j < delay_cycles; j = j + 1) begin
                    rand_step();
                    tick(0, seed[2:0], line, key, 0, load ? 5'b10010 : 5'b10001);
                    waits = waits + 1;
                end
                rand_step();
                if (cancel) begin
                    reset_all(3'b111, line, key, seed[0]);
                    cancellations = cancellations + 1;
                end else begin
                    tick(0, seed[2:0], line, key, 1, load ? 5'b01000 : 5'b00000);
                    if (load) begin
                        resident[line] = key;
                        valid_mask[line] = 1;
                    end
                end
            end
            if (op[1:0] == 2'b11) simultaneous = simultaneous + 1;
        end
    endtask

    task automatic random_stream(input [31:0] init_seed, input integer n);
        integer k;
        reg [5:0] line;
        reg [21:0] key;
        reg [2:0] op;
        begin
            seed = init_seed;
            for (k = 0; k < n; k = k + 1) begin
                rand_step();
                line = seed[9] ? {3'b000, seed[2:0]} : seed[5:0];
                key = seed[31:10];
                if (valid_mask[line] && seed[7]) key = resident[line];
                rand_step();
                case (seed[5:0])
                    0: op = FLUSH;
                    1: op = IDLE;
                    2: op = 3'b111;
                    3: op = 3'b011;
                    default: op = seed[9] ? RD : WR;
                endcase
                access_line(op, line, key, seed[10], seed[13:11], seed[19:14] == 0);
            end
        end
    endtask

    initial begin
        cycles = 0;
        read_hits = 0;
        read_misses = 0;
        write_hits = 0;
        write_misses = 0;
        invalidations = 0;
        cancellations = 0;
        waits = 0;
        simultaneous = 0;
        seed = 32'hdb391785;
        reset_all(3'b111, 63, '1, 1);
        reset_all(IDLE, 0, 0, 0);
        access_line(IDLE, 0, 0, 1, 0, 0);
        // Zero tag is initially invalid. Write hits pulse update for one
        // cycle. A colliding store must not evict the original line.
        access_line(RD, 0, 0, 1, 0, 0);
        access_line(RD, 0, 0, 0, 0, 0);
        access_line(WR, 0, 0, 1, 5, 0);
        access_line(WR, 0, '1, 0, 0, 0);
        access_line(RD, 0, 0, 0, 0, 0);
        access_line(RD, 0, '1, 0, 8, 0);
        access_line(3'b011, 0, '1, 0, 0, 0);
        access_line(3'b011, 0, 0, 1, 1, 0);
        access_line(3'b111, 0, 0, 1, 0, 0);
        access_line(RD, 0, 0, 0, 2, 1);
        access_line(RD, 0, 0, 0, 0, 0);
        access_line(WR, 0, 0, 0, 0, 1);
        access_line(RD, 0, 0, 0, 0, 0);
        access_line(FLUSH, 0, 0, 0, 0, 0);

        // Fill all 64 indices, then require 128 consecutive read hits.
        for (i = 0; i < 64; i = i + 1)
            access_line(RD, i, 22'h35c000 + i, i[0], i % 3, 0);
        for (i = 0; i < 128; i = i + 1)
            access_line(RD, i[5:0], 22'h35c000 + i[5:0], i[1], 0, 0);

        // Check full tag comparison with single-bit conflicts.
        for (b = 0; b < 22; b = b + 1) begin
            access_line(WR, 63, 22'h35c03f ^ (22'b1 << b), 1, b % 2, 0);
            access_line(RD, 63, 22'h35c03f, 1, 0, 0);
        end
        access_line(FLUSH, 31, '1, 1, 0, 0);
        for (i = 0; i < 64; i = i + 1)
            access_line(WR, i, 22'h35c000 + i, i[0], 0, 0);
        random_stream(32'h357c2e8a, 450);

        access_line(IDLE, 0, 0, 0, 0, 0);
        access_line(IDLE, 63, '1, 1, 0, 0);
        if (read_hits < 128 || read_misses < 64 || write_hits < 1 ||
            write_misses < 64 || invalidations < 2 || waits < 10 ||
            cancellations < 2 || simultaneous < 2)
            $fatal(1, "Incomplete directed cache coverage");
        $display("cache cycles=%0d read_hit=%0d read_miss=%0d write_hit=%0d write_miss=%0d flush=%0d aborted=%0d wait_cycles=%0d",
            cycles, read_hits, read_misses, write_hits, write_misses,
            invalidations, cancellations, waits);
        fd = $fopen("result.txt", "w");
        if (fd == 0) $fatal(1, "Cannot open completion record");
        $fdisplay(fd, "PASS");
        $fclose(fd);
        $finish;
    end
endmodule
