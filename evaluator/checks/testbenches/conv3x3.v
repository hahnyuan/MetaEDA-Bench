`timescale 1ns/1ps
module testbench;
    reg clk, rst, valid, image_mode;
    reg [7:0] lane0, lane1, lane2;
    wire [12:0] out_data;
    conv3x3 dut (.clk(clk), .rst(rst), .valid(valid), .image_mode(image_mode),
                 .lane0(lane0), .lane1(lane1), .lane2(lane2), .out_data(out_data));

    // Model the two streams as circular histories of signed integers. No
    // register or bit-lane names inside the DUT participate in verification.
    integer coeff[0:8], pixels[0:8];
    integer kp, xp;
    integer pending, expected;
    integer edges, image_count, coeff_count, idle_count, reset_count;
    integer pos_count, neg_count, min_count, max_count;
    integer low_seen, high_seen;
    reg [31:0] seed;
    integer i, j, rep, lane, fd;

    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end
    initial begin
        #900000;
        $fatal(1,"Convolution watchdog expired");
    end

    function automatic integer decode(input [7:0] bits);
        decode = bits;
        if (bits[7]) decode = decode - 256;
    endfunction

    function automatic integer encode(input integer sum);
        integer q;
        begin
            // Mathematical floor for negatives, independent of slice widths.
            q = (sum < 0) ? -((-sum+63)/64) : (sum/64);
            encode = q + 4096;
        end
    endfunction

    task automatic check_now(input integer between);
        begin
            if (out_data !== expected[12:0])
                $fatal(1, "edge %0d, between=%0d rst=%b valid=%b image=%b expected=%0d got=%b",
                       edges, between, rst, valid, image_mode, expected, out_data);
        end
    endtask

    task automatic sample(input reset, input load, input mode,
                          input [7:0] a, input [7:0] b, input [7:0] c);
        integer k, window_sum, row, col;
        begin
            if (edges > 0) @(negedge clk);
            rst=reset; valid=load; image_mode=mode;
            lane0=a; lane1=b; lane2=c;
            #2;
            if (edges > 0) check_now(1);
            @(posedge clk);
            edges=edges+1;
            if (reset) begin
                for (k=0;k<9;k=k+1) begin
                    coeff[k]=0;
                    pixels[k]=0;
                end
                kp=0; xp=0; pending=0; expected=4096;
                reset_count=reset_count+1;
            end else begin
                if (load && mode) begin
                    expected=encode(pending);
                    image_count=image_count+1;
                    if (pending>0) pos_count=pos_count+1;
                    if (pending<0) neg_count=neg_count+1;
                    if (pending==-146304) min_count=min_count+1;
                    if (pending==147456) max_count=max_count+1;
                    if (pending==-1) low_seen=1;
                    if (pending==64) high_seen=1;
                end
                window_sum=0;
                for (row=0;row<3;row=row+1)
                    for (col=0;col<3;col=col+1)
                        window_sum=window_sum+
                            coeff[3*((kp+row)%3)+col]*pixels[3*((xp+row)%3)+col];
                pending=window_sum;
                if (!load) idle_count=idle_count+1;
                else if (mode) begin
                    pixels[3*xp]=decode(a);
                    pixels[3*xp+1]=decode(b);
                    pixels[3*xp+2]=decode(c);
                    xp=(xp+1)%3;
                end else begin
                    coeff_count=coeff_count+1;
                    coeff[3*kp]=decode(a);
                    coeff[3*kp+1]=decode(b);
                    coeff[3*kp+2]=decode(c);
                    kp=(kp+1)%3;
                end
            end
            #2;
            check_now(0);
        end
    endtask

    task automatic flush;
        begin
            sample(1,1,1,127,0,128);
            sample(1,0,0,1,2,3);
        end
    endtask

    task automatic rng;
        begin
            seed = seed ^ (seed<<13);
            seed = seed ^ (seed>>17);
            seed = seed ^ (seed<<5);
        end
    endtask

    task automatic random_stream(input integer n, input [31:0] s);
        integer r;
        begin
            seed=s;
            for (r=0;r<n;r=r+1) begin
                rng();
                if (r%353==133) flush();
                if (r%128<48)
                    sample(0,1,1,seed[7:0],seed[15:8],seed[23:16]);
                else
                    sample(0,|seed[25:24],|seed[27:26],seed[7:0],seed[15:8],seed[23:16]);
            end
        end
    endtask

    initial begin
        edges=0; image_count=0; coeff_count=0; idle_count=0; reset_count=0;
        pos_count=0; neg_count=0; min_count=0; max_count=0;
        low_seen=0; high_seen=0;
        flush();

        // -1 gives 4095. Test partially loaded windows including first output.
        sample(0,1,0,-1,0,0);
        sample(0,1,1,1,0,0);
        sample(0,1,1,0,0,0);
        sample(0,1,1,0,0,0);
        if (out_data !== 13'd4095) $fatal(1,"Negative fraction boundary");
        sample(0,0,1,127,13,55);
        sample(0,1,0,8,0,0);
        sample(0,1,1,8,0,0);
        sample(0,0,0,123,100,56);
        sample(0,1,1,2,0,0);
        if (out_data !== 13'd4097) $fatal(1,"Idle cycle must advance arithmetic");

        // All nine products reach their exact positive and negative limits.
        for (i=0;i<3;i=i+1) sample(0,1,0,128,128,128);
        for (i=0;i<6;i=i+1) sample(0,1,1,128,128,128);
        if (out_data !== 13'd6400) $fatal(1,"Maximum sum");
        for (i=0;i<6;i=i+1) sample(0,1,1,127,127,127);
        if (out_data !== 13'd1810) $fatal(1,"Minimum sum");

        // Force an idle reset from a non-default output and populated windows.
        // The first edge must reset even without a load. The second edge is
        // also idle so an implementation that waits for valid cannot recover.
        sample(1,0,0,63,192,4);
        if (out_data !== 13'd4096) $fatal(1,"Reset while idle, first edge");
        sample(1,0,1,11,29,37);
        if (out_data !== 13'd4096) $fatal(1,"Reset while idle, second edge");
        // Expose stale pixel or coefficient state after the idle reset.
        sample(0,1,1,127,127,127);
        sample(0,1,0,64,0,0);
        sample(0,1,1,0,0,0);
        sample(0,1,1,0,0,0);
        if (out_data !== 13'd4223) $fatal(1,"First post-reset product");
        // A simultaneous coefficient load must also lose to reset.
        sample(1,1,0,127,63,31);
        sample(1,1,1,255,127,0);
        // Cover the other idle-reset selector with a non-default output.
        sample(0,1,0,0,-64,0);
        sample(0,1,1,0,51,0);
        sample(0,1,1,0,0,0);
        sample(0,1,1,0,0,0);
        if (out_data !== 13'd4045) $fatal(1,"Second idle reset setup");
        sample(1,0,1,201,191,187);
        sample(1,0,0,193,197,211);
        sample(0,1,1,-5,4,-3);
        sample(0,1,1,125,-3,5);
        sample(0,1,1,12,58,43);

        // Exercise coefficient/image pairing with each of nine impulse taps.
        for (i=0;i<9;i=i+1) begin
            for (j=0;j<3;j=j+1)
                sample(0,1,0,i==3*j ? -64:0,i==3*j+1 ? -64:0,i==3*j+2 ? -64:0);
            for (j=0;j<7;j=j+1) sample(0,1,1,3*j+1,3*j+2,3*j+3);
        end
        for (i=0;i<3;i=i+1) sample(0,1,0,1,0,0);
        for (i=0;i<3;i=i+1) sample(0,1,1,0,0,0);
        for (i=-128;i<128;i=i+1) begin
            sample(0,1,1,i,42,99);
            sample(0,1,1,0,-i,i);
            sample(0,1,1,0,i,-i);
        end
        random_stream(1536,32'h381c207e);
        flush();
        sample(0,1,1,128,127,255);
        sample(0,1,1,63,64,65);
        if (image_count < 1600 || coeff_count<100 || idle_count<100 ||
            pos_count<150 || neg_count<150 || !min_count || !max_count ||
            !low_seen || !high_seen || reset_count<8)
            $fatal(1,"Required functional coverage was not reached");
        $display("conv3x3 edges=%0d image=%0d kernel=%0d hold=%0d reset=%0d positive=%0d negative=%0d",
                 edges,image_count,coeff_count,idle_count,reset_count,pos_count,neg_count);
        fd=$fopen("result.txt","w");
        if (!fd) $fatal(1,"Cannot open result.txt");
        $fdisplay(fd,"PASS");
        $fclose(fd);
        $finish;
    end
endmodule
