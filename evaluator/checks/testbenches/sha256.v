`timescale 1ns/1ps
module testbench;
    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;
    reg [511:0] data_in = 0;
    wire [255:0] hash_out;
    wire valid;
    sha256 dut(.clk(clk), .rst_n(rst_n), .start(start), .data_in(data_in),
               .hash_out(hash_out), .valid(valid));
    always #5 clk = ~clk;

    // FIPS 180-4. Compute a complete abstract block at each request. No
    // dependency on DUT state, internal pipeline, or schedule implementation.
    localparam [255:0] IV = 256'h6a09e667bb67ae853c6ef372a54ff53a510e527f9b05688c1f83d9ab5be0cd19;
    localparam [2047:0] K = {
        256'h428a2f9871374491b5c0fbcfe9b5dba53956c25b59f111f1923f82a4ab1c5ed5,
        256'hd807aa9812835b01243185be550c7dc372be5d7480deb1fe9bdc06a7c19bf174,
        256'he49b69c1efbe47860fc19dc6240ca1cc2de92c6f4a7484aa5cb0a9dc76f988da,
        256'h983e5152a831c66db00327c8bf597fc7c6e00bf3d5a7914706ca635114292967,
        256'h27b70a852e1b21384d2c6dfc53380d13650a7354766a0abb81c2c92e92722c85,
        256'ha2bfe8a1a81a664bc24b8b70c76c51a3d192e819d6990624f40e3585106aa070,
        256'h19a4c1161e376c082748774c34b0bcb5391c0cb34ed8aa4a5b9cca4f682e6ff3,
        256'h748f82ee78a5636f84c878148cc7020890befffaa4506cebbef9a3f7c67178f2
    };

    function automatic [31:0] rr(input [31:0] v, input integer n);
        rr = (v >> n) | (v << (32-n));
    endfunction

    function automatic [255:0] compress(input [511:0] blk);
        reg [31:0] w[0:63];
        reg [31:0] x, y, lo, hi, ch, maj, a, b, c, d, e, f, g, h;
        reg [255:0] state;
        integer i;
        begin
            for (i=0; i<16; i=i+1)
                w[i] = blk[511-32*i -: 32];
            for (i=16; i<64; i=i+1) begin
                x = w[i-15];
                y = w[i-2];
                lo = rr(x,7) ^ rr(x,18) ^ (x>>3);
                hi = rr(y,17) ^ rr(y,19) ^ (y>>10);
                w[i] = w[i-7] + w[i-16] + lo + hi;
            end
            {a,b,c,d,e,f,g,h} = IV;
            for (i=0; i<64; i=i+1) begin
                ch = g ^ (e & (f ^ g));
                maj = (a & b) | ((a | b) & c);
                x = h + (rr(e,6) ^ rr(e,11) ^ rr(e,25)) + ch
                      + K[2047-32*i -: 32] + w[i];
                y = (rr(a,2) ^ rr(a,13) ^ rr(a,22)) + maj;
                {a,b,c,d,e,f,g,h} = {x+y,a,b,c,d+x,e,f,g};
            end
            state = {a,b,c,d,e,f,g,h};
            for (i=0; i<256; i=i+32)
                compress[i +: 32] = state[i +: 32] + IV[i +: 32];
        end
    endfunction

    localparam [511:0] EMPTY = {1'b1,511'b0};
    localparam [511:0] ABC   = {32'h61626380,416'b0,64'h18};
    localparam [511:0] LONG55 = {
        256'h000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f,
        256'h202122232425262728292a2b2c2d2e2f303132333435368000000000000001b8
    };

    // Check independent known answers before using the reference function.
    initial begin
        if (compress(EMPTY) !== 256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 ||
            compress(ABC) !== 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad ||
            compress(LONG55) !== 256'h463eb28e72f82e0a96c0a4cc53690c571281131f672aa229e0d45ae59b598b59)
            $fatal(1, "Oracle self-test failed");
        if ($bits(dut.data_in)!=512 || $bits(dut.hash_out)!=256 ||
            $bits(dut.valid)!=1 || $bits(dut.start)!=1 ||
            $bits(dut.rst_n)!=1 || $bits(dut.clk)!=1)
            $fatal(1, "Incorrect port widths");
        #200000;
        $fatal(1, "SHA-256 watchdog timeout");
    end

    integer cycle = 0;
    integer due = -1;
    integer completed = 0, starts = 0, aborted = 0;
    reg exp_valid = 0;
    reg [255:0] exp_hash = 0;
    reg [255:0] pending;
    task automatic check_outputs;
        begin
            if (valid !== exp_valid)
                $fatal(1, "cycle %0d valid got %b expected %b",cycle,valid,exp_valid);
            if (hash_out !== exp_hash)
                $fatal(1, "cycle %0d digest got %h expected %h valid=%b",
                       cycle,hash_out,exp_hash,exp_valid);
        end
    endtask

    task automatic tick(input reset_n, input launch, input [511:0] blk);
        begin
            @(negedge clk);
            rst_n = reset_n;
            start = launch;
            data_in = blk;
            if (!reset_n) begin
                if (due >= 0) aborted = aborted+1;
                due = -1;
                exp_valid = 0;
                exp_hash = 0;
            end
            // Asynchronous reset assertion, otherwise reject input glitches
            // that change outputs before the clock samples the new request.
            #2;
            check_outputs();
            @(posedge clk);
            cycle = cycle+1;
            exp_valid = 0;
            if (reset_n && launch) begin
                if (due >= 0) aborted = aborted+1;
                pending = compress(blk);
                due = cycle+64;
                starts = starts+1;
            end else if (cycle == due) begin
                exp_valid = 1;
                exp_hash = pending;
                due = -1;
                completed = completed+1;
            end
            #2;
            check_outputs();
        end
    endtask

    function automatic [31:0] mix(input [31:0] n);
        reg [31:0] x;
        begin
            x = n ^ (n << 13);
            x = x ^ (x >> 17);
            mix = x ^ (x << 5);
        end
    endfunction

    // Continuously change ignored data inputs without depending on simulator RNG.
    reg [31:0] noise = 32'h3085aca1;
    task automatic advance(input integer n);
        integer i;
        begin
            for (i=0; i<n; i=i+1) begin
                noise = mix(noise);
                tick(1,0,{16{noise}});
            end
        end
    endtask

    task automatic transact(input [511:0] blk);
        begin
            tick(1,1,blk);
            advance(64);
        end
    endtask

    task automatic random_bank(input [31:0] seed, input integer count);
        reg [511:0] msg;
        reg [31:0] x;
        integer i, j;
        begin
            x = seed;
            for (i=0; i<count; i=i+1) begin
                for (j=0; j<512; j=j+32) begin
                    x = mix(x);
                    msg[j +: 32] = x;
                end
                advance(x[2:0]);
                if (i%5 == 0) begin
                    tick(1,1,~msg);
                    advance(x[11:6]);
                end
                transact(msg);
            end
        end
    endtask

    integer fd, j, target;
    initial begin
        tick(0,1,ABC);
        tick(0,0,0);
        // Three successive blocks at the maximum non-cancelling rate.
        transact(EMPTY);
        transact(ABC);
        transact(LONG55);
        // Assert reset immediately after a result. Check before next posedge.
        tick(0,1,EMPTY);
        advance(66);
        transact(0);
        transact({512{1'b1}});
        transact({64{8'haa}});
        transact({64{8'h55}});
        transact(512'b1);
        // Held start, interrupted middle round, then restart exactly on the
        // discarded block's due edge.
        tick(1,1,ABC);
        tick(1,1,EMPTY);
        advance(24);
        tick(1,1,~LONG55);
        advance(63);
        transact(LONG55);
        // Reset wins over simultaneous completion and launch.
        tick(1,1,EMPTY);
        advance(63);
        tick(0,1,ABC);
        advance(66);
        // Reset in-flight, then immediately reuse the core.
        tick(1,1,~ABC);
        advance(15);
        tick(0,0,0);
        transact(ABC);
        random_bank(32'hc0de51ee,20);
        target = 30;
        advance(70);
        if (due != -1 || completed != target || starts != aborted+completed)
            $fatal(1, "Incorrect completion accounting");
        $display("SHA-256 cycles=%0d starts=%0d aborted=%0d completed=%0d",
                 cycle,starts,aborted,completed);
        fd = $fopen("result.txt","w");
        if (!fd) $fatal(1,"Cannot open result.txt");
        $fdisplay(fd,"PASS");
        $fclose(fd);
        $finish;
    end
endmodule
