`timescale 1ns/1ps
module testbench;
    reg clk = 0;
    reg rst = 1;
    reg in_valid = 0, out_ready = 0;
    reg [127:0] in_key = 0, in_block = 0;
    reg [7:0] in_tag = 0;
    wire in_ready, out_valid;
    wire [127:0] out_block;
    wire [7:0] out_tag;

    aes128_block dut (
        .clk(clk), .rst(rst),
        .in_valid(in_valid), .in_ready(in_ready), .in_key(in_key),
        .in_block(in_block), .in_tag(in_tag),
        .out_valid(out_valid), .out_ready(out_ready),
        .out_block(out_block), .out_tag(out_tag)
    );

    always #5 clk = !clk;
    initial begin
        repeat (100000) @(posedge clk);
        $fatal(1,"Watchdog expired");
    end

    // Derive the byte permutation algebraically, independently of the DUT.
    function automatic [7:0] multiply(input [7:0] a, input [7:0] b);
        integer i;
        begin
            multiply = 0;
            for (i=0; i<8; i=i+1) begin
                if (b[i]) multiply = multiply ^ a;
                a = (a << 1) ^ (a[7] ? 8'h1b : 8'h00);
            end
        end
    endfunction

    function automatic [7:0] substitute(input [7:0] a);
        integer i;
        reg [7:0] v;
        begin
            // a^254, with 0 mapped to 0 before the affine transformation.
            v = 1;
            for (i=7; i>=0; i=i-1) begin
                v = multiply(v,v);
                if (i>0) v = multiply(v,a);
            end
            substitute = v ^ {v[6:0],v[7]} ^ {v[5:0],v[7:6]} ^
                         {v[4:0],v[7:5]} ^ {v[3:0],v[7:4]} ^ 8'h63;
        end
    endfunction

    reg [7:0] sub [0:255];

    function automatic [127:0] encrypt_block(input [127:0] k, input [127:0] p);
        reg [7:0] w [0:175];
        reg [7:0] s [0:15];
        reg [7:0] r [0:15];
        reg [7:0] rc, sum, t;
        integer i, col, row, base, round;
        begin
            for (i=0; i<16; i=i+1) begin
                w[i] = k[127-8*i -: 8];
                s[i] = p[127-8*i -: 8] ^ w[i];
            end
            rc = 1;
            for (i=16; i<176; i=i+1) begin
                t = w[i-4];
                if ((i%16)<4) begin
                    t = sub[w[i-4-(i%4)+((i+1)%4)]];
                    if ((i%16)==0) begin
                        t = t ^ rc;
                        rc = multiply(rc,2);
                    end
                end
                w[i] = w[i-16] ^ t;
            end
            for (round=1; round<=10; round=round+1) begin
                for (col=0; col<4; col=col+1)
                    for (row=0; row<4; row=row+1)
                        r[4*col+row] = sub[s[4*((col+row)%4)+row]];
                for (col=0; col<4; col=col+1) begin
                    base = 4*col;
                    sum = r[base] ^ r[base+1] ^ r[base+2] ^ r[base+3];
                    for (row=0; row<4; row=row+1) begin
                        t = r[base+row];
                        if (round<10)
                            t = t ^ sum ^ multiply(t ^ r[base+((row+1)%4)],2);
                        s[base+row] = t ^ w[16*round+base+row];
                    end
                end
            end
            for (i=0; i<16; i=i+1)
                encrypt_block[127-8*i -: 8] = s[i];
        end
    endfunction

    function automatic [31:0] advance(input [31:0] x);
        begin
            x = x ^ (x << 13);
            x = x ^ (x >> 17);
            advance = x ^ (x << 5);
        end
    endfunction

    // Transaction ordinals restart at reset. Only the head can be presented.
    reg [127:0] expected [0:511];
    reg [7:0] tags [0:511];
    integer arrival [0:511];
    integer allowance [0:511];
    integer cycle=0, head=0, tail=0, first_seen=-1;
    integer last_present=-1, last_retire=-1;
    integer issued=0, retired=0, flushed=0, stalled=0, simultaneous=0;
    integer same_peak=0, changed_peak=0;
    reg [127:0] last_key;
    reg take_in, take_out;
    reg [31:0] noise = 32'ha71e9c4f;

    task automatic tick(input reset_now, input offer, input [127:0] key,
                        input [127:0] block_data, input [7:0] tag, input ready);
        integer due, start_at, elapsed;
        begin
            @(negedge clk);
            rst = reset_now;
            in_valid = offer;
            out_ready = ready;
            noise = advance(noise);
            in_key = offer ? key : {noise,~noise,noise,~noise};
            in_block = offer ? block_data : {~noise,noise,~noise,noise};
            in_tag = offer ? tag : noise[12:5];

            // Check the settled handshake just before the next rising edge.
            #4;
            cycle = cycle + 1;
            take_in = 0;
            take_out = 0;
            if (rst) begin
                if ({in_ready,out_valid} !== 2'b00)
                    $fatal(1,"Handshake enabled or unknown in reset at %0d",cycle);
                flushed = flushed + tail-head;
                head = 0;
                tail = 0;
                first_seen = -1;
                last_retire = -1;
                last_present = -1;
            end else begin
                if ((out_valid !== 1'b0) && (out_valid !== 1'b1))
                    $fatal(1,"Unknown out_valid at %0d",cycle);
                take_out = out_valid && out_ready;
                if (in_ready !== ((tail-head<2) || take_out))
                    $fatal(1,"Incorrect in_ready at %0d, outstanding=%0d, retire=%b",
                           cycle,tail-head,take_out);
                take_in = in_ready && in_valid;
                if (take_in && take_out) simultaneous = simultaneous+1;
                if (head == tail) begin
                    if (out_valid) $fatal(1,"Unexpected output at %0d",cycle);
                end else begin
                    start_at = (last_present > arrival[head]) ? last_present : arrival[head];
                    due = start_at + allowance[head];
                    if (last_retire >= due) due = last_retire+1;
                    if (!out_valid) begin
                        if (first_seen >= 0)
                            $fatal(1,"Blocked result withdrawn at %0d",cycle);
                        if (cycle >= due)
                            $fatal(1,"Missing result at %0d, deadline=%0d, tag=%h",
                                   cycle,due,tags[head]);
                    end else begin
                        if ({out_block,out_tag} !== {expected[head],tags[head]})
                            $fatal(1,"Bad result at %0d: got %h/%h expected %h/%h",
                                   cycle,out_block,out_tag,expected[head],tags[head]);
                        if (first_seen < 0) begin
                            if (cycle > due) $fatal(1,"Late result at %0d",cycle);
                            first_seen = cycle;
                            elapsed = cycle - start_at;
                            if (out_ready && last_retire==last_present) begin
                                if (allowance[head]==53 && elapsed>same_peak)
                                    same_peak = elapsed;
                                if (allowance[head]==67 && elapsed>changed_peak)
                                    changed_peak = elapsed;
                            end
                        end
                        if (take_out) begin
                            last_present = first_seen;
                            last_retire = cycle;
                            first_seen = -1;
                            head = head+1;
                            retired = retired+1;
                        end else stalled = stalled+1;
                    end
                end
                if (take_in) begin
                    if (tail>=512) $fatal(1,"Scoreboard capacity");
                    arrival[tail] = cycle;
                    allowance[tail] = (tail!=0 && last_key==in_key) ? 53 : 67;
                    last_key = in_key;
                    expected[tail] = encrypt_block(in_key,in_block);
                    tags[tail] = in_tag;
                    tail = tail+1;
                    issued = issued+1;
                end
            end
            @(posedge clk);
            #1;
        end
    endtask

    task automatic drain;
        begin
            while (head<tail) tick(0,0,0,0,0,1);
        end
    endtask

    task automatic send(input [127:0] key, input [127:0] data, input [7:0] tag);
        begin
            tick(0,1,key,data,tag,1);
            while (!take_in) tick(0,1,key,data,tag,1);
        end
    endtask

    task automatic known(input [127:0] key, input [127:0] data, input [127:0] answer,
                         input [7:0] tag);
        begin
            if (encrypt_block(key,data) !== answer)
                $fatal(1,"Oracle failed known-answer check");
            send(key,data,tag);
        end
    endtask

    localparam [127:0] K0 = 128'h000102030405060708090a0b0c0d0e0f;
    localparam [127:0] P0 = 128'h00112233445566778899aabbccddeeff;
    localparam [127:0] K1 = 128'h2b7e151628aed2a6abf7158809cf4f3c;
    localparam [127:0] P1 = 128'h6bc1bee22e409f96e93d7e117393172a;

    // The producer and sink consume separate streams of random bits.
    task automatic burst(input integer count, input integer mode, input [31:0] seed);
        reg [31:0] x, sink;
        reg [127:0] k, p;
        reg [7:0] tag;
        integer i, j, gap, pause_left;
        begin
            x = seed;
            sink = seed ^ 32'h987a56fe;
            k = K0;
            pause_left = 0;
            for (i=0; i<count; i=i+1) begin
                for (j=0; j<128; j=j+32) begin
                    x = advance(x);
                    p[j +: 32] = x;
                end
                x = advance(x);
                tag = x[7:0];
                gap = 0;
                case (mode)
                    0: k = K1;
                    1: k = (i%2) ? K0 : K1;
                    2: begin
                        if (!x[0]) gap = x[5:1];
                        if (x[8:7]!=0) begin
                            for (j=0; j<128; j=j+32) begin
                                x = advance(x);
                                k[j +: 32] = x;
                            end
                        end
                        if (i%13==0) pause_left = 140;
                    end
                endcase
                repeat (gap) tick(0,0,0,0,0,1);
                take_in = 0;
                while (!take_in) begin
                    sink = advance(sink);
                    if (pause_left>0) pause_left = pause_left-1;
                    tick(0,1,k,p,tag,(mode!=2) || (pause_left==0 && sink[2:0]<3));
                end
            end
            drain();
        end
    endtask

    integer i, fd;
    initial begin
        for (i=0; i<256; i=i+1) sub[i] = substitute(i);
        tick(1,1,K0,P0,8'hf0,1);
        tick(1,0,0,0,0,0);
        known(K0,P0,128'h69c4e0d86a7b0430d8cdb78070b4c55a,8'h00);
        known(0,0,128'h66e94bd4ef8a2c3b884cfa59ca342b2e,8'hff);
        known(K1,P1,128'h3ad77bb40d7a3660a89ecaf32466ef97,8'hff);
        known(K1,128'hae2d8a571e03ac9c9eb76fac45af8e51,
              128'hf5d3d58503b9699de785895a96fdbaaf,8'h82);
        drain();
        repeat (7) tick(0,0,0,0,0,1);
        send(K1,~P0,8'h23);
        drain();

        // Force a full window and permit no retirements until both results
        // have had time to finish. The third request stays offered throughout.
        tick(0,1,~128'b0,~128'b0,8'h00,0);
        tick(0,1,0,~128'b0,8'hff,0);
        repeat (160) tick(0,1,K1,P1,8'h55,0);
        tick(0,1,K1,P1,8'h55,1);
        tick(0,1,K1,P1,8'h55,1);
        drain();
        burst(10,0,32'h3edc9845);
        burst(10,1,32'hdd298549);

        // Reset during an offered, blocked result, then during active work.
        tick(0,1,K0,P0,8'h11,0);
        tick(0,1,K0,P1,8'h22,0);
        repeat (140) tick(0,0,0,0,0,0);
        tick(1,1,K0,P1,8'h33,1);
        tick(0,1,K0,P1,8'h44,0);
        tick(0,1,K1,P1,8'h55,0);
        repeat (7) tick(0,0,0,0,0,0);
        tick(1,0,0,0,0,0);
        tick(0,1,K1,P0,8'h66,0);
        repeat (37) tick(0,0,0,0,0,0);
        tick(1,1,K1,P1,8'h77,1);
        repeat (70) tick(0,0,0,0,0,1);
        burst(20,2,32'hba7c124f);

        repeat (140) tick(0,0,0,0,0,1);
        if (head!=tail || issued!=retired+flushed || flushed<5 || stalled==0 ||
            simultaneous==0 || retired!=49)
            $fatal(1,"Accounting error: issued=%0d retired=%0d flushed=%0d",
                   issued,retired,flushed);
        $display("AES cycles=%0d issued=%0d retired=%0d flushed=%0d stalled=%0d simultaneous=%0d same_peak=%0d changed_peak=%0d",
                 cycle,issued,retired,flushed,stalled,simultaneous,same_peak,changed_peak);
        fd = $fopen("result.txt","w");
        if (!fd) $fatal(1,"Cannot open result.txt");
        $fdisplay(fd,"PASS");
        $fclose(fd);
        $finish;
    end
endmodule
