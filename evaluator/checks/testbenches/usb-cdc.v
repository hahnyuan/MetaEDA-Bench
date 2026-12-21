`timescale 1ns/1ps
// USB FS host. The interface, descriptor values and control sequences follow
// the single-channel CDC example. No PHY or internal DUT signals are shared.
module testbench;
    reg clk=0, rst_n=1, out_ready=0, in_valid=0;
    reg [7:0] in_data=0;
    reg [1:0] host=2'b00;
    wire dp_pu,tx_en,dp_tx,dn_tx,configured,out_valid,in_ready;
    wire [10:0] frame;
    wire [7:0] out_data;
    wire [1:0] bus_lines=tx_en?{dp_tx,dn_tx}:host;
    usb_cdc dut(.clk(clk),.rst_n(rst_n),.dp_rx(bus_lines[1]),.dn_rx(bus_lines[0]),
        .dp_pu(dp_pu),.tx_en(tx_en),.dp_tx(dp_tx),.dn_tx(dn_tx),
        .configured(configured),.frame(frame),.out_valid(out_valid),
        .out_data(out_data),.out_ready(out_ready),
        .in_valid(in_valid),.in_data(in_data),.in_ready(in_ready));
    always #10.417 clk=~clk;
    localparam [1:0] J=2'b10, K=2'b01, SE0=2'b00;
    localparam [7:0] SETUP=8'h2d, OUT=8'he1, IN=8'h69, SOF=8'ha5,
        ACK=8'hd2, NAK=8'h5a, STALL=8'h1e, D0=8'hc3, D1=8'h4b;
    integer cycles=0, requests=0, responses=0, out_count=0, in_count=0;
    reg allowed_tx=0, attached=0, check_usb=0, check_cfg=0;
    reg blocked=0, may_deliver=0, require_unconfigured=0;
    reg [7:0] blocked_byte;
    reg [6:0] addr=0;
    reg in_toggle=0,out_toggle=0;
    reg [31:0] rng=32'h23b5a73d;

    always @(posedge clk) begin
        cycles=cycles+1;
        if(cycles>1350000) $fatal(1,"USB watchdog");
        if(check_usb) begin
            if(^{dp_pu,tx_en,configured,frame,out_valid,in_ready} === 1'bx)
                $fatal(1,"X/Z on USB control or frame at cycle %0d",cycles);
            if(attached && !dp_pu) $fatal(1,"Unexpected detach");
            if(!allowed_tx && tx_en) $fatal(1,"Unsolicited transmission or bus collision");
            if(require_unconfigured && configured!==1'b0)
                $fatal(1,"Configuration before status ACK");
            if(check_cfg && !configured) $fatal(1,"Lost configuration");
            if(blocked && (!out_valid || out_data!==blocked_byte)) $fatal(1,"Unstable under backpressure");
            if(out_valid && (^out_data===1'bx || !may_deliver)) $fatal(1,"Bad or unexpected application OUT data");
            blocked=out_valid && !out_ready;
            blocked_byte=out_data;
            if(out_valid && out_ready) out_count=out_count+1;
            if(in_valid && in_ready) in_count=in_count+1;
        end
    end

    // Reflected CRC implementations, first transmitted bit at vector bit 0.
    function automatic [4:0] crc5(input [10:0] x);
        reg [4:0] c;
        integer i;
        begin
            c=5'h1f;
            for(i=0;i<11;i=i+1) c=(c>>1)^((c[0]^x[i])?5'h14:5'h00);
            crc5=~c;
        end
    endfunction
    function automatic [15:0] crc16(input [63:0] x,input integer n);
        reg [15:0] c;
        integer i;
        begin
            c=16'hffff;
            for(i=0;i<8*n;i=i+1) c=(c>>1)^((c[0]^x[i])?16'ha001:16'h0000);
            crc16=~c;
        end
    endfunction
    function automatic [95:0] datagram(input [7:0] pid,input [63:0] data,input integer n);
        reg [95:0] w;
        begin
            w={24'd0,data,pid};
            w[8*(n+1)+:16]=crc16(data,n);
            datagram=w;
        end
    endfunction
    task automatic wait_clk(input integer n);
        repeat(n) @(negedge clk);
    endtask

    // Drive host bits at falling clock edges. Each symbol spans four complete clocks.
    task automatic send(input [95:0] w,input integer bytes);
        integer i,ones;
        reg [1:0] state_line;
        reg [103:0] allbits;
        begin
            requests=requests+1;
            wait_clk(5);
            state_line=J;
            ones=0;
            allbits={w,8'h80};
            for(i=0;i<(bytes+1)*8;i=i+1) begin
                if(allbits[i]) ones=ones+1;
                else begin state_line=~state_line; ones=0; end
                host=state_line;
                wait_clk(4);
                if(ones==6) begin
                    state_line=~state_line;
                    host=state_line;
                    wait_clk(4);
                    ones=0;
                end
            end
            host=SE0; wait_clk(8);
            host=J; wait_clk(4);
        end
    endtask
    task automatic token(input [7:0] pid,input [6:0] device,input [3:0] ep);
        send({crc5({ep,device}),ep,device,pid},3);
    endtask
    task automatic sample_symbol(input [1:0] symbol,input integer index);
        integer j;
        begin
            for(j=0;j<4;j=j+1) begin
                if(tx_en!==1'b1 || {dp_tx,dn_tx}!==symbol)
                    $fatal(1,"Reply %0d bit %0d expected %b, got %b (enable %b)",responses,index,symbol,{dp_tx,dn_tx},tx_en);
                wait_clk(1);
            end
        end
    endtask

    // Compare a complete reply, including sync, PID complement, bit stuffing,
    // CRC and EOP. A response start can move relative to the four sample phases.
    task automatic reply(input [95:0] w,input integer bytes);
        integer t,i,ones;
        reg [1:0] symbol;
        reg [103:0] expected;
        begin
            responses=responses+1;
            t=0;
            allowed_tx=1;
            // t=0 is the falling edge at the end of host EOP. Sample t=40
            // before timing out so K from rising edge 40 is accepted.
            while(!(tx_en===1'b1 && {dp_tx,dn_tx}===K)) begin
                if(t>=40) $fatal(1,"No timely response %0d, expected PID %h",responses,w[7:0]);
                if(tx_en===1'b1 && {dp_tx,dn_tx}!==J) $fatal(1,"Invalid preamble");
                wait_clk(1); t=t+1;
            end
            symbol=J;
            ones=0;
            expected={w,8'h80};
            for(i=0;i<(bytes+1)*8;i=i+1) begin
                if(expected[i]) ones=ones+1;
                else begin symbol=~symbol; ones=0; end
                sample_symbol(symbol,i);
                if(ones==6) begin symbol=~symbol; sample_symbol(symbol,i); ones=0; end
            end
            sample_symbol(SE0,i);
            sample_symbol(SE0,i+1);
            sample_symbol(J,i+2);
            if(tx_en!==1'b0) $fatal(1,"Device held bus beyond EOP");
            allowed_tx=0;
        end
    endtask
    task automatic frame_tx(input [10:0] value,input bad);
        reg [10:0] before_frame;
        begin
            before_frame=frame;
            send({crc5(value)^{4'b0,bad},value,SOF},3);
            wait_clk(40);
            if(frame!==(bad?before_frame:value)) $fatal(1,"SOF or CRC5 error");
        end
    endtask
    task automatic usb_reset;
        begin
            check_cfg=0;
            host=SE0;
            wait_clk(480);
            host=J;
            wait_clk(65);
            addr=0; out_toggle=0; in_toggle=0;
            require_unconfigured=1;
            if({frame,configured,out_valid}!==13'b0) $fatal(1,"Bus reset failed");
        end
    endtask
    task automatic setup_request(input [7:0] kind,input [7:0] code,
                                 input [15:0] value,input [15:0] idx,input [15:0] length);
        begin
            token(SETUP,addr,0);
            send(datagram(D0,{length,idx,value,code,kind},8),11);
            reply(ACK,1);
        end
    endtask
    task automatic control_read(input [7:0] kind,input [7:0] code,input [15:0] value,
                                input [15:0] idx,input [15:0] length,
                                input [535:0] seq_bytes,input integer count);
        integer off,n;
        reg toggle;
        reg [63:0] payload;
        integer j;
        begin
            setup_request(kind,code,value,idx,length);
            toggle=1;
            for(off=0;off<count;off=off+8) begin
                n=(count-off>=8)?8:count-off;
                payload=0;
                for(j=0;j<n;j=j+1)
                    payload[8*j+:8]=seq_bytes[8*(count-off-j-1)+:8];
                token(IN,addr,0);
                reply(datagram(toggle?D1:D0,payload,n),n+3);
                send(ACK,1);
                toggle=~toggle;
            end
            token(OUT,addr,0);
            send(datagram(D1,0,0),3);
            reply(ACK,1);
        end
    endtask
    task automatic status_in(input commit_configuration);
        begin
            token(IN,addr,0);
            reply(datagram(D1,0,0),3);
            send(ACK,1);
            if(commit_configuration) require_unconfigured=0;
            wait_clk(44);
        end
    endtask
    task automatic enumerate_device(input [6:0] newaddr,input full);
        begin
            control_read(8'h80,6,16'h0100,0,8,64'h1201000202000008,8);
            if(full) control_read(8'h80,6,16'h0100,0,64,144'h1201000202000008501d3061100100000001,18);
            setup_request(0,5,newaddr,0,0);
            status_in(0);
            addr=newaddr;
            token(IN,0,0); wait_clk(48);
            control_read(8'h80,8,0,0,1,0,1);
            if(full) begin
                control_read(8'h80,6,16'h0200,0,255,
                    {72'h090243000201008032,72'h090400000102020100,
                     40'h0524001001,40'h0524010001,32'h04240200,40'h0524060001,
                     56'h070582030800ff,72'h09040100020a000000,
                     56'h07050102080000,56'h07058102080000},67);
                setup_request(8'h80,6,16'h0300,0,255);
                token(IN,addr,0);
                reply(STALL,1);
            end
            if(configured!==1'b0) $fatal(1,"Premature configuration");
            setup_request(0,9,1,0,0);
            status_in(1);
            if(configured!==1'b1) $fatal(1,"Configuration did not commit");
            check_cfg=1;
            control_read(8'h80,8,0,0,1,1,1);
            token(IN,addr,2); reply(NAK,1);
            token(IN,addr,1); reply(NAK,1);
            token(IN,addr+1,1); wait_clk(48);
        end
    endtask
    task automatic check_acm;
        begin
            control_read(8'h80,0,0,0,2,0,2);
            control_read(8'h81,10,0,1,1,0,1);
            control_read(8'ha1,8'h21,0,0,7,0,7);
            setup_request(8'h21,8'h20,0,0,7);
            token(OUT,addr,0);
            send(datagram(D1,64'h000800000001c200,7),10);
            reply(ACK,1);
            status_in(0);
            setup_request(8'h21,8'h22,3,0,0);
            status_in(0);
        end
    endtask
    task automatic write_out(input [63:0] bytes,input integer n,input [7:0] pid,input [7:0] response_pid);
        begin
            token(OUT,addr,1);
            send(datagram(pid,bytes,n),n+3);
            may_deliver=1;
            reply(response_pid,1);
        end
    endtask
    task automatic drain(input [63:0] bytes,input integer n);
        integer done,t,prior;
        begin
            prior=out_count;
            done=0; t=0;
            wait_clk(19);
            while(done<n && t<128) begin
                out_ready=(t%7!=0 && t%7!=1);
                @(posedge clk);
                if(out_valid && out_ready) begin
                    if(out_data!==bytes[8*done+:8]) $fatal(1,"Application OUT byte %0d got %02x expected %02x",done,out_data,bytes[8*done+:8]);
                    done=done+1;
                end
                @(negedge clk);
                t=t+1;
            end
            if(done!=n || out_count!=prior+n) $fatal(1,"Missing OUT bytes");
            may_deliver=0;
            wait_clk(20);
            out_ready=0;
        end
    endtask
    task automatic send_out(input [63:0] bytes,input integer n);
        begin
            write_out(bytes,n,out_toggle?D1:D0,ACK);
            out_toggle=~out_toggle;
            drain(bytes,n);
        end
    endtask
    task automatic enqueue(input [63:0] bytes,input integer n);
        integer i,t,prior;
        begin
            prior=in_count;
            for(i=0;i<n;i=i+1) begin
                in_data=bytes[8*i+:8];
                in_valid=1;
                t=0;
                @(posedge clk);
                while(in_ready!==1 && t<32) begin
                    t=t+1;
                    @(posedge clk);
                end
                if(t==32) $fatal(1,"IN backpressure stuck");
                @(negedge clk);
                in_valid=0;
            end
            if(in_count!=prior+n) $fatal(1,"Missing IN handshakes");
            wait_clk(20);
        end
    endtask
    task automatic take_in(input [63:0] bytes,input integer n,input ack_response);
        begin
            token(IN,addr,1);
            reply(datagram(in_toggle?D1:D0,bytes,n),n+3);
            if(ack_response) begin
                send(ACK,1);
                in_toggle=~in_toggle;
                wait_clk(20);
            end else wait_clk(64);
        end
    endtask
    task automatic check_in(input [63:0] bytes,input integer n,input retry);
        begin
            enqueue(bytes,n);
            if(retry) take_in(bytes,n,0);
            take_in(bytes,n,1);
            if(n==8) take_in(0,0,1);
            token(IN,addr,1);
            reply(NAK,1);
        end
    endtask
    task automatic check_out_errors;
        reg [95:0] corrupted;
        begin
            // A CRC error must not publish any bytes or advance the OUT toggle.
            token(OUT,addr,1);
            corrupted=datagram(out_toggle?D1:D0,64'hff007edc,4);
            corrupted[40]=~corrupted[40];
            send(corrupted,7); wait_clk(80);
            send_out(64'hff007edc,4);
            // Retry of just-accepted OUT after a lost ACK. Do not deliver twice.
            token(OUT,addr,1);
            send(datagram(out_toggle?D0:D1,64'hff007edc,4),7);
            reply(ACK,1);
            wait_clk(32);
            // Keep the application stalled. A second full OUT packet cannot fit.
            write_out(64'hffe1fa0080c355f0,8,out_toggle?D1:D0,ACK);
            out_toggle=~out_toggle;
            write_out(64'h55aa3c49acffe0f1,8,out_toggle?D1:D0,NAK);
            drain(64'hffe1fa0080c355f0,8);
            send_out(64'h55aa3c49acffe0f1,8);
        end
    endtask
    task automatic advance_rng;
        rng={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
    endtask
    task automatic randomized(input integer count);
        integer i,j,n;
        reg [63:0] bytes;
        begin
            for(i=0;i<count;i=i+1) begin
                for(j=0;j<64;j=j+1) begin advance_rng(); bytes[j]=rng[31]; end
                n=(i%8)+1;
                wait_clk(rng[2:0]);
                frame_tx(rng[12:2],0);
                send_out(bytes,n);
                check_in(~bytes,n,rng[11]);
            end
        end
    endtask
    integer fd,attach_cycles;
    initial begin
        #2 rst_n=0; wait_clk(16);
        if({tx_en,dp_pu,configured,frame,out_valid}!==15'b0) $fatal(1,"Invalid power reset");
        rst_n=1;
        check_usb=1;
        require_unconfigured=1;
        attach_cycles=0;
        while(!dp_pu && attach_cycles<900000) begin
            wait_clk(1); attach_cycles=attach_cycles+1;
        end
        if(!dp_pu || attach_cycles<768000) $fatal(1,"Invalid pull-up delay %0d",attach_cycles);
        attached=1;
        host=J; wait_clk(4800);
        $display("USB attach after %0d clocks",attach_cycles);
        usb_reset();
        frame_tx(11'h313,0);
        frame_tx(11'h775,1);
        enumerate_device(7'd7,1);
        $display("USB configured at cycle %0d",cycles);
        check_acm();
        check_out_errors();
        check_in(64'h1234ffff0000abff,8,1);
        check_in(64'hff,1,1);
        randomized(4);
        wait_clk(64);
        usb_reset();
        if(out_count==0 || in_count==0) $fatal(1,"No bulk transfers");
        $display("USB checked %0d cycles, host %0d packets, device %0d packets, OUT %0d IN %0d bytes",cycles,requests,responses,out_count,in_count);
        fd=$fopen("result.txt","w");
        if(!fd) $fatal(1,"Cannot open result.txt");
        $fdisplay(fd,"PASS"); $fclose(fd);
        $finish;
    end
endmodule
