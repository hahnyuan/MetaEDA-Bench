`timescale 1ns/1ps
module testbench;
    reg clk, rst;
    reg [6:0] s_axis_cmd_address;
    reg s_axis_cmd_start, s_axis_cmd_read, s_axis_cmd_write, s_axis_cmd_write_multiple;
    reg s_axis_cmd_stop, s_axis_cmd_valid;
    wire s_axis_cmd_ready;
    reg [7:0] s_axis_data_tdata;
    reg s_axis_data_tlast, s_axis_data_tvalid;
    wire s_axis_data_tready;
    wire [7:0] m_axis_data_tdata;
    wire m_axis_data_tlast, m_axis_data_tvalid;
    reg m_axis_data_tready;
    wire scl_o, sda_o, busy, bus_control, bus_active, missed_ack;
    reg slave_scl, slave_sda;
    wire scl_i = scl_o & slave_scl;
    wire sda_i = sda_o & slave_sda;
    reg [15:0] prescale;
    reg stop_on_idle;
    i2c_master dut(
        .clk(clk), .rst(rst), .s_axis_cmd_address(s_axis_cmd_address),
        .s_axis_cmd_start(s_axis_cmd_start), .s_axis_cmd_read(s_axis_cmd_read),
        .s_axis_cmd_write(s_axis_cmd_write), .s_axis_cmd_write_multiple(s_axis_cmd_write_multiple),
        .s_axis_cmd_stop(s_axis_cmd_stop), .s_axis_cmd_valid(s_axis_cmd_valid),
        .s_axis_cmd_ready(s_axis_cmd_ready), .s_axis_data_tdata(s_axis_data_tdata),
        .s_axis_data_tlast(s_axis_data_tlast), .s_axis_data_tvalid(s_axis_data_tvalid),
        .s_axis_data_tready(s_axis_data_tready), .m_axis_data_tdata(m_axis_data_tdata),
        .m_axis_data_tlast(m_axis_data_tlast), .m_axis_data_tvalid(m_axis_data_tvalid),
        .m_axis_data_tready(m_axis_data_tready), .scl_i(scl_i), .scl_o(scl_o),
        .sda_i(sda_i), .sda_o(sda_o), .busy(busy), .bus_active(bus_active),
        .bus_control(bus_control), .missed_ack(missed_ack), .prescale(prescale),
        .stop_on_idle(stop_on_idle));

    initial begin clk=0; forever #5 clk=~clk; end
    initial begin #60000000; $fatal(1,"I2C watchdog"); end
    integer cycles, commands, writes, reads, stretches, nacks, restarts, resets;
    integer fd, j, passno, count;
    reg active, prev_sda, produce, rx_pending, rx_last;
    reg [7:0] rx_byte;
    reg [31:0] seed;
    wire [7:0] ctrl = {scl_o,sda_o,busy,bus_control,bus_active,missed_ack,s_axis_cmd_ready,s_axis_data_tready};

    task automatic rnd;
        begin
            seed=seed^(seed<<13); seed=seed^(seed>>17); seed=seed^(seed<<5);
        end
    endtask

    // One edge per time slot. Resolved bus changes are detected independently
    // from commands, with a one-clock report latency after sampling a change.
    task automatic tick(input cs, input ds, input b, input own,
                        input nack, input cr, input wr);
        reg [7:0] expect_ctrl;
        reg sampled_sda, sampled_scl, accept_cmd, accept_tx, accept_rx;
        begin
            #1;
            sampled_sda=sda_i;
            sampled_scl=scl_i;
            accept_cmd=s_axis_cmd_valid && s_axis_cmd_ready;
            accept_tx=s_axis_data_tvalid && s_axis_data_tready;
            accept_rx=m_axis_data_tvalid && m_axis_data_tready;
            if (rst) begin active=0; rx_pending=0; end
            else begin
                if(accept_rx) begin rx_pending=0; reads=reads+1; end
                if(produce) begin
                    if(rx_pending) $fatal(1,"overlapping receive test");
                    rx_pending=1;
                end
            end
            expect_ctrl={cs,ds,b,own,active,nack,cr,wr};
            @(posedge clk); #2; cycles=cycles+1;
            if(ctrl!==expect_ctrl)
                $fatal(1,"edge %0d control {SCL SDA busy control active miss cmdready txready}=%b expected %b P=%0d",
                       cycles,ctrl,expect_ctrl,prescale);
            if(m_axis_data_tvalid!==rx_pending || (rx_pending && {m_axis_data_tlast,m_axis_data_tdata} !== {rx_last,rx_byte}))
                $fatal(1,"edge %0d read output got valid/last/data %b %b %h wanted %b %b %h",
                    cycles,m_axis_data_tvalid,m_axis_data_tlast,m_axis_data_tdata,rx_pending,rx_last,rx_byte);
            produce=0;
            if(!rst && sampled_scl && prev_sda!=sampled_sda) active=~sampled_sda;
            prev_sda=sampled_sda;
            if(!rst && accept_cmd) begin
                commands=commands+1;
                s_axis_cmd_valid=0; s_axis_cmd_address=~s_axis_cmd_address;
                s_axis_cmd_start=0; s_axis_cmd_read=0; s_axis_cmd_stop=0;
                s_axis_cmd_write=0; s_axis_cmd_write_multiple=0;
            end
            if(!rst && accept_tx) begin
                writes=writes+1; s_axis_data_tvalid=0; s_axis_data_tlast=~s_axis_data_tlast;
                s_axis_data_tdata=~s_axis_data_tdata;
            end
            if(!rst && nack) nacks=nacks+1;
        end
    endtask

    task automatic idle;
        begin tick(1,1,0,0,0,1,0); end
    endtask

    task automatic reset_bus;
        begin
            rst=1; slave_scl=1; slave_sda=1;
            s_axis_cmd_valid=0; s_axis_cmd_address=0; s_axis_cmd_read=0;
            s_axis_cmd_start=0; s_axis_cmd_stop=0; s_axis_cmd_write=0;
            s_axis_cmd_write_multiple=0; stop_on_idle=0;
            s_axis_data_tdata=0; s_axis_data_tlast=0; s_axis_data_tvalid=0;
            m_axis_data_tready=0;
            repeat(4) tick(1,1,0,0,0,0,0);
            rst=0; resets=resets+1;
            idle();
        end
    endtask

    localparam integer STOP=0, READ=1, WRITE=2, MULTI=3, IGNORE=4;
    task automatic cmd(input [6:0] addr, input integer op, input st, input sp);
        begin
            if(s_axis_cmd_ready!==1 || s_axis_cmd_valid) $fatal(1,"invalid command scheduling");
            s_axis_cmd_valid=1; s_axis_cmd_address=addr;
            s_axis_cmd_start=st; s_axis_cmd_stop=sp;
            s_axis_cmd_read=(op==READ || op==IGNORE);
            s_axis_cmd_write=(op==WRITE || op==IGNORE);
            s_axis_cmd_write_multiple=(op==MULTI);
        end
    endtask

    // Physical primitives are run-length encodings of pin-level timing.
    // Controller ownership, settled bus levels and all three handshakes
    // are checked on every edge, including every stretched/blocked slot.
    task automatic start_wave(input repeated, input already_busy);
        begin
            if(repeated) begin
                restarts=restarts+1;
                tick(0,1,already_busy,1,0,0,0);
                repeat(prescale) tick(0,1,1,1,0,0,0);
                repeat(prescale+3) tick(1,1,1,1,0,0,0);
            end
            tick(1,0,repeated|already_busy,repeated,0,0,0);
            repeat(prescale) tick(1,0,1,repeated,0,0,0);
            repeat(prescale+1) tick(0,0,1,repeated,0,0,0);
            tick(0,0,1,1,0,0,0);
        end
    endtask

    task automatic stop_wave(input nack, input from_write_hold);
        begin
            tick(0,0,!from_write_hold,1,nack,from_write_hold,0);
            stop_on_idle=0;
            repeat(prescale) tick(0,0,1,1,0,0,0);
            repeat(prescale+3) tick(1,0,1,1,0,0,0);
            repeat(prescale+1) tick(1,1,1,1,0,0,0);
            tick(1,1,1,0,0,0,0);
            idle();
        end
    endtask

    task automatic bit_wave(input from_peer, input value,
                            input integer stretch, input nack, input was_idle);
        reg drive;
        begin
            drive=from_peer | value;
            slave_sda=from_peer ? value : 1'b1;
            slave_scl=(stretch==0);
            tick(0,drive,!was_idle,1,nack,was_idle && (stop_on_idle || (s_axis_cmd_stop && !s_axis_cmd_read && !s_axis_cmd_write)),0);
            repeat(prescale) tick(0,drive,1,1,0,0,0);
            tick(1,drive,1,1,0,0,0);
            if(stretch>0) begin
                stretches=stretches+1;
                repeat(stretch) tick(1,drive,1,1,0,0,0);
                slave_scl=1;
            end
            #1;
            if({scl_i,sda_i}!=={1'b1,value}) $fatal(1,"bad resolved bus at %0d",cycles);
            repeat(2*prescale+2+from_peer) tick(1,drive,1,1,0,0,0);
            tick(0,drive,1,1,0,0,0);
            slave_sda=1;
            repeat(prescale+1) tick(0,drive,1,1,0,0,0);
        end
    endtask

    task automatic tx_byte(input [7:0] datum, input nack, input integer stretch);
        integer k;
        begin
            for(k=7;k>=0;k=k-1) bit_wave(0,datum[k],k==3 ? stretch:0,0,0);
            bit_wave(1,nack,stretch/2,0,0);
        end
    endtask

    task automatic send_write(input [6:0] addr, input integer bytes,
            input [7:0] first, input sp, input force_start, input held,
            input same_addr, input addr_nack, input data_nack, input integer stretch);
        integer k;
        reg [7:0] datum;
        begin
            cmd(addr,bytes==1 ? WRITE : MULTI,force_start,sp);
            if(held && same_addr && !force_start) begin
                tick(0,1,0,1,0,0,1);
            end else begin
                start_wave(held,0);
                tx_byte({addr,1'b0},addr_nack,stretch);
                tick(0,1,1,1,addr_nack,0,1);
            end
            for(k=0;k<bytes;k=k+1) begin
                rnd(); datum=(k==0) ? first : seed[7:0];
                repeat(seed[10:8]) tick(0,1,1,1,0,0,1);
                s_axis_data_tvalid=1; s_axis_data_tdata=datum;
                s_axis_data_tlast=bytes==1 ? seed[11] : (k==bytes-1);
                tick(0,1,1,1,0,0,0);
                tx_byte(datum,data_nack,stretch);
                if(k+1<bytes) begin
                    tick(0,1,1,1,data_nack,0,0);
                    tick(0,1,1,1,0,0,1);
                end else if(sp) stop_wave(data_nack,0);
                else begin
                    tick(0,1,1,1,data_nack,0,0);
                    tick(0,1,0,1,0,1,0);
                end
            end
        end
    endtask

    // previous mode: 0 idle, 1 writing, 2 reading.
    task automatic send_read(input [6:0] addr, input [7:0] datum, input sp,
            input force_start, input integer previous, input same_addr,
            input addr_nack, input integer stretch, input integer stalled);
        integer k;
        reg need_start;
        begin
            need_start=previous!=2 || force_start || !same_addr;
            cmd(addr, READ, force_start, sp);
            if(previous==2) bit_wave(0,need_start,0,0,1);
            if(need_start) begin
                start_wave(previous!=0,previous==2);
                tx_byte({addr,1'b1}, addr_nack, stretch);
                tick(0,1,1,1,addr_nack,0,0);
            end
            rx_byte=datum; rx_last=sp; m_axis_data_tready=stalled==0;
            for(k=7;k>=0;k=k-1)
                bit_wave(1,datum[k],k==5 ? stretch:0,0,0);
            produce=1;
            if(sp) begin
                bit_wave(0,1,0,0,0);
                stop_wave(0,0);
                repeat(stalled) idle();
                m_axis_data_tready=1; idle();
            end else begin
                tick(0,1,1,1,0,0,0);
                repeat(stalled) tick(0,1,0,1,0,0,0);
                m_axis_data_tready=1;
                tick(0,1,0,1,0,0,0);
                tick(0,1,0,1,0,1,0);
            end
            m_axis_data_tready=0;
        end
    endtask

    task automatic end_hold(input after_read, input auto_stop);
        begin
            repeat(3) tick(0,1,0,1,0,1,0);
            if(auto_stop) stop_on_idle=1;
            else cmd(0,STOP,0,1);
            if(after_read) bit_wave(0,1,0,0,1);
            stop_wave(0,!after_read);
            idle();
        end
    endtask
    task automatic early_write(input [6:0] addr, input [7:0] value, input from_read);
        begin
            if(!from_read) begin
                slave_sda=0; repeat(4) idle();
                if(bus_active!==1 || bus_control!==0) $fatal(1,"external start");
            end
            cmd(addr,WRITE,0,1);
            s_axis_data_tdata=value; s_axis_data_tvalid=1; s_axis_data_tlast=0;
            if(from_read) begin
                bit_wave(0,1,0,0,1);
                start_wave(1,1);
            end else begin
                tick(1,1,0,0,0,0,0);
                repeat(7) tick(1,1,1,0,0,0,0);
                slave_sda=1;
                repeat(2) tick(1,1,1,0,0,0,0);
                start_wave(0,1);
            end
            tx_byte({addr,1'b0},0,4);
            tick(0,1,1,1,0,0,1);
            tick(0,1,1,1,0,0,0);
            tx_byte(value,1,1);
            stop_wave(1,0);
        end
    endtask

    task automatic random_sweep(input [31:0] state0, input integer cases);
        integer n;
        reg [6:0] addr;
        reg [31:0] word;
        begin
            seed=state0;
            for(n=0;n<cases;n=n+1) begin
                rnd(); word=seed; addr=word[6:0];
                prescale=1+word[9:7]; idle();
                case(n%5)
                  0: send_write(addr,1,word[18:11],1,word[10],0,0,word[23],word[24],word[30:25]);
                  1: send_write(addr,2+word[20:19],word[18:11],1,0,0,0,0,word[21],word[30:27]);
                  2: send_read(addr,word[18:11],1,0,0,0,word[23],word[30:25],word[22:19]);
                  3: begin
                    send_write(addr,1,word[18:11],0,0,0,0,0,0,word[28:25]);
                    send_read(addr,word[27:20],1,word[29],1,1,0,0,word[22:19]);
                  end
                  4: begin
                    send_read(addr,word[18:11],0,0,0,0,0,0,word[22:19]);
                    send_read(addr,word[26:19],1,0,2,1,0,word[30:27],0);
                  end
                endcase
            end
        end
    endtask

    initial begin
        cycles=0; commands=0; writes=0; reads=0; stretches=0;
        nacks=0; restarts=0; resets=0; produce=0; prescale=2; seed=32'h12adf020;
        reset_bus();
        cmd(0,STOP,0,1); idle();
        cmd(7'h21,IGNORE,1,1); idle();
        send_write(7'h50,1,8'ha4,1,0,0,0,0,0,0);
        send_write(7'h40,4,8'h30,0,0,0,0,1,1,17);
        send_write(7'h40,1,8'hff,0,0,1,1,0,0,0);
        send_write(7'h40,1,8'h00,0,1,1,1,0,0,0);
        send_write(7'h3f,1,8'h01,0,0,1,0,0,0,0);
        send_read(7'h3f,8'h95,0,0,1,1,0,21,7);
        send_read(7'h3f,8'ha1,0,0,2,1,0,3,0);
        send_read(7'h3f,8'h80,0,1,2,1,0,0,4);
        send_read(7'h0,8'h00,1,0,2,0,0,0,0);
        send_read(7'h7f,8'hff,1,0,0,0,1,0,4);
        send_read(7'h1,8'h81,0,0,0,0,0,0,0); end_hold(1,0);
        send_read(7'h7e,8'h7e,0,0,0,0,0,0,0); end_hold(1,1);
        send_write(7'h11,1,8'h77,0,0,0,0,0,0,0); end_hold(0,0);
        send_write(7'h11,1,8'h88,0,0,0,0,0,0,0); end_hold(0,1);
        early_write(7'h18,8'h34,0);
        send_read(7'h31,8'h44,0,0,0,0,0,0,3);
        early_write(7'h31,8'h12,1);
        // Cancel a stretched transfer, then verify recovery.
        cmd(7'h7a,READ,1,1); start_wave(0,0);
        slave_scl=0;
        repeat(prescale+1) tick(0,1,1,1,0,0,0);
        repeat(43) tick(1,1,1,1,0,0,0);
        reset_bus();
        prescale=1; idle();
        send_write(0,1,8'h80,1,0,0,0,0,0,0);
        prescale=16'h0103; idle();
        send_read(7'h55,8'hf0,1,0,0,0,0,2,5);
        random_sweep(32'h8ba9770b,20);
        repeat(5) idle();
        if(rx_pending || commands<40 || writes<20 || reads<17 || restarts<9 ||
           nacks<8 || stretches<30 || resets<2)
            $fatal(1,"insufficient coverage");
        $display("I2C cycles=%0d commands=%0d writes=%0d reads=%0d NACK=%0d stretch=%0d repeat=%0d reset=%0d", cycles,commands,writes,reads,nacks,stretches,restarts,resets);
        fd=$fopen("result.txt","w");
        if(fd==0) $fatal(1,"cannot write result");
        $fdisplay(fd,"PASS"); $fclose(fd); $finish;
    end
endmodule
