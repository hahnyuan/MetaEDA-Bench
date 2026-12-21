`timescale 1ns/1ps
module testbench;
    reg clk = 0;
    reg reset_n, read_request, write_request, uart_rx;
    reg [4:0] rw_address;
    reg [3:0] write_strobe;
    reg [31:0] write_data;
    wire read_response, write_response, uart_tx, uart_irq;
    wire [31:0] read_data;
    rvx_uart dut(.clk(clk), .reset_n(reset_n), .rw_address(rw_address),
        .read_request(read_request), .read_response(read_response), .read_data(read_data),
        .write_request(write_request), .write_strobe(write_strobe), .write_data(write_data),
        .write_response(write_response), .uart_rx(uart_rx), .uart_tx(uart_tx), .uart_irq(uart_irq));

    always #5 clk = ~clk;
    initial begin #6500000; $fatal(1, "UART watchdog"); end

    // External wire model uses absolute cycle timestamps. No DUT internal paths.
    wire [35:0] pins = {read_response, write_response, read_data, uart_tx, uart_irq};
    reg [35:0] expected;
    reg [31:0] div_value, read_value;
    reg [9:0] packet;
    reg [7:0] received, assembled;
    reg pending;
    integer now_tick, tx_pos, tx_begin, rx_pos, sampled, first_low;
    integer tx_count, tx_done, rx_count, clears, ignored, overlap, clipped;
    integer bad_strobes, bus_duplex, reset_count;
    reg [31:0] seed;

    task automatic check_outputs(input bit after_edge);
        begin
            if(pins !== expected)
                $fatal(1, "edge=%0d after=%b rst_n=%b addr=%02x rd=%b wr=%b strobe=%x rx=%b B=%08h expected={rdack,wrack,data,tx,irq}=%09x got=%09x",
                    now_tick, after_edge, reset_n, rw_address, read_request, write_request,
                    write_strobe, uart_rx, div_value, expected, pins);
        end
    endtask

    task automatic tick(input bit enabled, input [4:0] addr, input bit rd, input bit wr,
                        input [3:0] strobe, input [31:0] value, input bit rx);
        reg accept;
        reg tx_level;
        integer elapsed;
        begin
            @(negedge clk);
            reset_n=enabled; rw_address=addr; read_request=rd; write_request=wr;
            write_strobe=strobe; write_data=value; uart_rx=rx;
            #2;
            if(now_tick>0) check_outputs(0);
            @(posedge clk);
            now_tick=now_tick+1;
            accept=enabled && wr && (strobe==1 || strobe==3 || strobe==15);
            read_value=0;
            if(enabled && rd) begin
                case(addr)
                    4: read_value=received;
                    8: read_value={30'b0,pending,(div_value!=0 && tx_pos==10)};
                    12: read_value=div_value;
                    default: read_value=0;
                endcase
            end
            if(enabled && rd && wr) bus_duplex=bus_duplex+1;
            if(enabled && wr && !accept) bad_strobes=bad_strobes+1;
            if(!enabled) reset_count=reset_count+1;
            if(!enabled || div_value==0) begin
                tx_pos=10; rx_pos=-1; first_low=-1; received=0; pending=0;
            end else begin
                // Position 10 denotes line idle, 0..9 are complete frame slots.
                if(tx_pos==10) begin
                    if(accept && addr==0) begin
                        packet={1'b1,value[7:0],1'b0}; tx_pos=0;
                        tx_begin=now_tick; tx_count=tx_count+1;
                    end
                end else begin
                    if(accept && addr==0) ignored=ignored+1;
                    elapsed=now_tick-tx_begin;
                    if($unsigned(elapsed)>=div_value) begin
                        tx_begin=now_tick; tx_pos=tx_pos+1;
                        if(tx_pos==10) tx_done=tx_done+1;
                    end
                end
                if(pending) begin
                    if(rd && addr==4) begin pending=0; clears=clears+1; end
                end else if(rx_pos<0) begin
                    if(rx) begin
                        if(first_low>=0) clipped=clipped+1;
                        first_low=-1;
                    end else begin
                        if(first_low<0) first_low=now_tick;
                        elapsed=now_tick-first_low+1;
                        if($unsigned(elapsed)>=(div_value>>1)) begin
                            sampled=now_tick; rx_pos=0; first_low=-1;
                        end
                    end
                end else begin
                    elapsed=now_tick-sampled;
                    if($unsigned(elapsed)>=div_value) begin
                        sampled=now_tick;
                        if(rx_pos==8) begin
                            pending=1; received=assembled; rx_pos=-1; rx_count=rx_count+1;
                        end else begin
                            assembled[rx_pos]=rx; rx_pos=rx_pos+1;
                        end
                    end
                end
                if(tx_pos<10 && rx_pos>=0) overlap=overlap+1;
            end
            if(!enabled) div_value=0;
            else if(accept && addr==12) div_value=value;
            tx_level=(tx_pos==10) ? 1'b1 : packet[tx_pos];
            expected={enabled && rd,accept,read_value,tx_level,pending};
            #2; check_outputs(1);
        end
    endtask

    task automatic advance_seed;
        begin
            seed=seed^(seed<<13); seed=seed^(seed>>17); seed=seed^(seed<<5);
        end
    endtask

    task automatic configure(input [31:0] n);
        begin
            tick(0,12,1,1,15,32'hffff_ffff,1);
            tick(1,12,1,1,1,n,1);
            tick(1,12,1,0,0,0,1);
        end
    endtask

    // Host drives an RX frame while an unrelated TX frame is sent.
    task automatic exchange(input integer period, input [7:0] rx_byte, input [7:0] tx_byte,
                            input bit stop_level, input bit read_at_completion);
        integer k, done, slot;
        reg [9:0] serial;
        reg rxd;
        begin
            configure(period);
            serial={stop_level,rx_byte,1'b0};
            done=((period<2)?1:period/2)-1+period*9;
            for(k=0;k<period*10;k=k+1) begin
                slot=k/period; rxd=serial[slot];
                if(k==0) tick(1,0,1,1,3,{24'hdeadde,tx_byte},rxd);
                else if(k==done && read_at_completion) tick(1,4,1,0,0,0,rxd);
                else if(k==1 || k==period*9) tick(1,0,0,1,15,~tx_byte,rxd);
                else tick(1,8,1,0,0,0,rxd);
            end
            // At the boundary itself TX remains busy to the bus.
            tick(1,0,0,1,15,8'hbc,1);
            if(uart_irq!==1 || received!==rx_byte || uart_tx!==1)
                $fatal(1, "frame edge or independently decoded byte mismatch");
            tick(1,8,1,0,0,0,1);
            if(read_data!==3) $fatal(1,"both ready and pending expected");
            tick(1,4,0,1,1,0,1);
            tick(1,4,1,1,3,0,1);
            if(read_data!=={24'b0,rx_byte} || uart_irq!==0) $fatal(1, "read-to-clear failure");
            tick(1,4,1,0,0,0,1);
            tick(1,8,1,0,0,0,1);
        end
    endtask

    task automatic randomized(input [31:0] initial_seed,input integer count);
        integer k;
        reg [4:0] a;
        reg [31:0] v;
        begin
            seed=initial_seed;
            configure(5);
            for(k=0;k<count;k=k+1) begin
                advance_seed();
                case(seed[2:0])
                    0,1: a=0;
                    2: a=4;
                    3: a=8;
                    4: a=12;
                    default:a=seed[12:8];
                endcase
                v=(a==12 && seed[16:14]!=0)?{27'b0,seed[21:17]}:seed;
                tick(seed[30:23]!=8'hff,a,seed[7],seed[6],seed[3]?4'hf:seed[25:22],v,seed[31]);
            end
        end
    endtask

    integer i,j,fd;
    reg [9:0] other;
    initial begin
        reset_n=0; rw_address=0; read_request=0; write_request=0;
        write_data=0; write_strobe=0; uart_rx=1;
        now_tick=0; tx_count=0; tx_done=0; rx_count=0; clears=0; overlap=0;
        ignored=0; clipped=0; bad_strobes=0; bus_duplex=0; reset_count=0;
        tick(0,0,0,0,0,0,1);
        // Disabled device accepts bus transactions but ignores traffic.
        repeat(40) tick(1,0,1,1,1,32'hffffff32,0);
        for(i=0;i<32;i=i+1) begin
            tick(1,12,1,1,15,32'h84218421,1);
            tick(1,i,1,1,15,32'h55aa0004^i,1);
            tick(1,i,1,0,0,0,1);
            tick(1,12,1,0,0,0,1);
        end
        for(i=0;i<16;i=i+1) begin
            configure(0);
            tick(1,12,1,1,i,32'hf0dba976+i,1);
            tick(1,12,1,0,0,0,1);
            configure(5);
            tick(1,0,0,1,i,i,1);
            repeat(52) tick(1,8,1,0,0,0,1);
        end
        exchange(1,0,8'hff,1,1);
        exchange(2,8'hff,8'h27,1,1);
        exchange(3,8'h3c,8'h81,0,1);
        exchange(6,8'h7f,8'hd2,1,0);
        exchange(13,8'ha8,8'h19,1,1);
        exchange(43,8'h0d,8'h7a,1,1);
        // A short low pulse must not start a frame. Keep the first byte
        // pending during another frame, then read once and resume.
        configure(8);
        repeat(3) tick(1,8,1,0,0,0,0);
        repeat(99) tick(1,8,1,0,0,0,1);
        for(j=0;j<3;j=j+1) begin
            other=j==0?10'b1_01101010_0:10'b1_11000011_0;
            for(i=0;i<80;i=i+1) tick(1,8,1,0,0,0,other[i/8]);
            if(j>0) begin
                tick(1,4,1,0,0,0,0);
                if(read_data!==(j==1?32'h6a:32'hc3)) $fatal(1,"pending byte changed");
            end
        end
        // Busy write exactly on the stop boundary, then immediate next frame.
        configure(4);
        tick(1,0,1,1,15,32'h9a,1);
        repeat(39) tick(1,8,1,0,0,0,1);
        tick(1,0,0,1,3,32'h5f,1);
        tick(1,0,0,1,3,32'ha3,1);
        repeat(43) tick(1,8,1,0,0,0,1);
        // Reprogram and disable during simultaneous activity.
        configure(11);
        tick(1,0,0,1,1,1,0);
        repeat(8) tick(1,8,1,0,0,0,0);
        tick(1,12,1,1,1,3,1);
        repeat(6) tick(1,8,1,0,0,0,0);
        tick(1,12,0,1,3,0,1);
        tick(1,8,1,0,0,0,0);
        configure(4);
        tick(1,0,0,1,15,7,0);
        repeat(15) tick(1,8,1,0,0,0,0);
        tick(0,0,1,1,15,4,1);
        configure(32'h80000003);
        tick(1,0,1,1,1,8'hff,0);
        repeat(131) tick(1,8,1,0,0,0,0);
        randomized(32'h912677a3,4096);
        if(tx_done<10 || rx_count<8 || overlap<100 || clears<8 || ignored<10 ||
           clipped==0 || reset_count<5 || bad_strobes<35 || bus_duplex<50)
            $fatal(1,"insufficient UART coverage");
        $display("UART cycles=%0d TX=%0d complete=%0d RX=%0d cleared=%0d duplex_cycles=%0d busy_writes=%0d clipped=%0d rejected_strobes=%0d concurrent_bus=%0d resets=%0d",
                 now_tick,tx_count,tx_done,rx_count,clears,overlap,ignored,clipped,bad_strobes,bus_duplex,reset_count);
        fd=$fopen("result.txt","w");
        if(!fd) $fatal(1,"no receipt");
        $fdisplay(fd,"PASS");
        $fclose(fd);
        $finish;
    end
endmodule
