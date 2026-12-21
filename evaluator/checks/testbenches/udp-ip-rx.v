`timescale 1ns/1ps

module testbench;
    reg clk=0, rst;
    reg sh_valid, sb_valid, sb_last, sb_user, mh_ready, mb_ready;
    reg [271:0] sh_data;
    reg [7:0] sb_data;
    wire sh_ready, sb_ready, mh_valid, mb_valid, mb_last, mb_user;
    wire [271:0] mh_data;
    wire [63:0] udp_fields;
    wire [7:0] mb_data;
    wire busy, h_err, p_err;

    udp_ip_rx dut(
        .clk(clk), .rst(rst),
        .s_ip_hdr_valid(sh_valid), .s_ip_hdr_ready(sh_ready),
        .s_eth_dest_mac(sh_data[271:224]), .s_eth_src_mac(sh_data[223:176]),
        .s_eth_type(sh_data[175:160]), .s_ip_version(sh_data[159:156]),
        .s_ip_ihl(sh_data[155:152]), .s_ip_dscp(sh_data[151:146]),
        .s_ip_ecn(sh_data[145:144]), .s_ip_length(sh_data[143:128]),
        .s_ip_identification(sh_data[127:112]), .s_ip_flags(sh_data[111:109]),
        .s_ip_fragment_offset(sh_data[108:96]), .s_ip_ttl(sh_data[95:88]),
        .s_ip_protocol(sh_data[87:80]), .s_ip_header_checksum(sh_data[79:64]),
        .s_ip_source_ip(sh_data[63:32]), .s_ip_dest_ip(sh_data[31:0]),
        .s_ip_payload_axis_tdata(sb_data), .s_ip_payload_axis_tvalid(sb_valid),
        .s_ip_payload_axis_tready(sb_ready), .s_ip_payload_axis_tlast(sb_last),
        .s_ip_payload_axis_tuser(sb_user),
        .m_udp_hdr_valid(mh_valid), .m_udp_hdr_ready(mh_ready),
        .m_eth_dest_mac(mh_data[271:224]), .m_eth_src_mac(mh_data[223:176]),
        .m_eth_type(mh_data[175:160]), .m_ip_version(mh_data[159:156]),
        .m_ip_ihl(mh_data[155:152]), .m_ip_dscp(mh_data[151:146]),
        .m_ip_ecn(mh_data[145:144]), .m_ip_length(mh_data[143:128]),
        .m_ip_identification(mh_data[127:112]), .m_ip_flags(mh_data[111:109]),
        .m_ip_fragment_offset(mh_data[108:96]), .m_ip_ttl(mh_data[95:88]),
        .m_ip_protocol(mh_data[87:80]), .m_ip_header_checksum(mh_data[79:64]),
        .m_ip_source_ip(mh_data[63:32]), .m_ip_dest_ip(mh_data[31:0]),
        .m_udp_source_port(udp_fields[63:48]), .m_udp_dest_port(udp_fields[47:32]),
        .m_udp_length(udp_fields[31:16]), .m_udp_checksum(udp_fields[15:0]),
        .m_udp_payload_axis_tdata(mb_data), .m_udp_payload_axis_tvalid(mb_valid),
        .m_udp_payload_axis_tready(mb_ready), .m_udp_payload_axis_tlast(mb_last),
        .m_udp_payload_axis_tuser(mb_user),
        .busy(busy), .error_header_early_termination(h_err),
        .error_payload_early_termination(p_err)
    );

    always #5 clk=~clk;
    initial begin
        #15000000;
        $fatal(1,"Timeout waiting for packet transport");
    end

    // Functional model uses accepted input bytes and an abstract output queue.
    // No internal DUT state is referenced. The byte index includes the UDP header.
    reg [271:0] metadata;
    reg [63:0] udp;
    reg [7:0] delayed_data;
    reg [9:0] pending [0:1];
    reg active, header_pending, err_h, err_p, can_take_byte, can_take_header;
    reg got_h, got_b;
    integer used, byte_count, terminal_index;
    integer cycle_number, headers_in, headers_out, stream_in, stream_out;
    integer trunc_h, trunc_p, padded, full, stalled_h, stalled_b, flushed;
    reg [31:0] random_word;
    task automatic advance_rng;
        begin
            random_word = random_word ^ (random_word << 13);
            random_word = random_word ^ (random_word >> 17);
            random_word = random_word ^ (random_word << 5);
        end
    endtask

    task automatic compare_outputs;
        reg [6:0] control;
        begin
            control={can_take_header,can_take_byte,header_pending,(used>0),active,err_h,err_p};
            if ({sh_ready,sb_ready,mh_valid,mb_valid,busy,h_err,p_err} !== control)
                $fatal(1,"cycle %0d offset %0d occupancy %0d control {inHready,inBready,outHvalid,outBvalid,busy,header_err,payload_err}=%b expected %b",
                       cycle_number,byte_count,used,{sh_ready,sb_ready,mh_valid,mb_valid,busy,h_err,p_err},control);
            if (header_pending && {mh_data,udp_fields} !== {metadata,udp})
                $fatal(1,"cycle %0d header=%h %h expected %h %h",cycle_number,mh_data,udp_fields,metadata,udp);
            if (used>0 && {mb_user,mb_last,mb_data} !== pending[0])
                $fatal(1,"cycle %0d output {user,last,data}=%h expected %h",cycle_number,{mb_user,mb_last,mb_data},pending[0]);
        end
    endtask

    task automatic enqueue(input [7:0] data, input final_beat, input user_bit);
        begin
            if (used>=2) $fatal(1,"Checker queue exceeded contractual capacity");
            pending[used]={user_bit,final_beat,data};
            used=used+1;
        end
    endtask

    // The driver changes inputs at the falling edge, checks handshake values
    // before the rising edge, then checks registered outputs after settling.
    task automatic tick;
        reg accept_capacity;
        begin
            #3;
            if (cycle_number!=0) compare_outputs();
            got_h=sh_valid && sh_ready && !rst;
            got_b=sb_valid && sb_ready && !rst;
            if (rst) begin
                if (cycle_number!=0 && (active || header_pending || used>0)) flushed=flushed+1;
                active=0; header_pending=0; used=0; byte_count=0;
                can_take_header=0; can_take_byte=0; err_h=0; err_p=0;
            end else begin
                accept_capacity=mb_ready || used==0;
                err_h=0; err_p=0;
                if (used==2) full=full+1;
                if (mh_valid && !mh_ready) stalled_h=stalled_h+1;
                if (mb_valid && !mb_ready) stalled_b=stalled_b+1;
                if (mh_valid && mh_ready) begin
                    headers_out=headers_out+1;
                    header_pending=0;
                end
                if (mb_valid && mb_ready) begin
                    stream_out=stream_out+1;
                    pending[0]=pending[1];
                    used=used-1;
                end
                if (got_h) begin
                    metadata=sh_data;
                    udp=0; active=1; byte_count=0;
                    headers_in=headers_in+1;
                end
                if (got_b) begin
                    byte_count=byte_count+1;
                    stream_in=stream_in+1;
                    if (byte_count<=8) begin
                        udp={udp[55:0],sb_data};
                        if (sb_last) begin
                            err_h=1;
                            trunc_h=trunc_h+1;
                        end else if (byte_count==8) begin
                            header_pending=1;
                            terminal_index=udp[31:16];
                            if (terminal_index<=8) terminal_index=terminal_index+65536;
                        end
                    end else if (sb_last) begin
                        if (byte_count<terminal_index) begin
                            err_p=1;
                            trunc_p=trunc_p+1;
                        end
                        if (byte_count>terminal_index) padded=padded+1;
                        enqueue(byte_count>terminal_index ? delayed_data : sb_data,1,sb_user || err_p);
                    end else if (byte_count<terminal_index) begin
                        enqueue(sb_data,0,sb_user);
                    end else if (byte_count==terminal_index) begin
                        delayed_data=sb_data;
                    end
                    if (sb_last) active=0;
                end
                can_take_header=!active && !header_pending;
                can_take_byte=active && (byte_count<8 || accept_capacity);
            end
            @(posedge clk);
            #2;
            cycle_number=cycle_number+1;
            compare_outputs();
            @(negedge clk);
        end
    endtask

    task automatic pause_or_reset(input do_reset, input integer count);
        integer k;
        begin
            rst=do_reset;
            sh_valid=0; sb_valid=0; mh_ready=1; mb_ready=1;
            for(k=0;k<count;k=k+1) tick();
            rst=0;
        end
    endtask

    // n is actual byte count from UDP byte 1 through TLAST. limit is the
    // declared UDP length. Modes 2 and 3 stall only one downstream channel.
    task automatic send_packet(input integer n, input integer limit, input integer mode,
                               input integer abort_at, input final_user);
        integer idx,k,age,no_progress;
        reg [63:0] prefix;
        begin
            advance_rng(); prefix[63:32]=random_word;
            advance_rng(); prefix[31:0]={limit[15:0],random_word[15:0]};
            sh_data=0;
            for(k=0;k<9;k=k+1) begin
                advance_rng();
                sh_data={sh_data[239:0],random_word};
            end
            if (headers_in==0) sh_data=0;
            if (headers_in==1) sh_data={272{1'b1}};
            sh_valid=1;
            idx=0; age=0; no_progress=0;
            sb_valid=0;
            while (idx<n && (abort_at==0 || idx<abort_at)) begin
                advance_rng();
                case(mode)
                    0: begin mh_ready=1; mb_ready=1; end
                    2: begin mh_ready=age>32; mb_ready=1; end
                    3: begin mh_ready=1; mb_ready=age>36; end
                    4: begin mh_ready=0; mb_ready=0; end
                    default: begin mh_ready=random_word[0] && random_word[1]; mb_ready=random_word[2] || random_word[3]; end
                endcase
                if (!sb_valid) begin
                    sb_valid=mode!=1 || (random_word[5:4]!=0);
                    sb_last=idx==n-1;
                    sb_user=sb_last ? final_user : random_word[13];
                    sb_data=idx<8 ? prefix[63-8*idx -: 8] : random_word[31:24];
                end
                if (!sh_valid) sh_data={sh_data[239:0],random_word};
                tick();
                if (got_h) sh_valid=0;
                if (got_b) begin
                    idx=idx+1;
                    sb_valid=0;
                end
                no_progress=(got_h||got_b) ? 0 : no_progress+1;
                if (no_progress>128) $fatal(1,"No progress at cycle %0d, idx=%0d",cycle_number,idx);
                age=age+1;
            end
            if (abort_at!=0) pause_or_reset(1,1);
        end
    endtask

    task automatic random_cases(input [31:0] rng_seed, input integer count);
        integer i,n,limit;
        begin
            random_word=rng_seed;
            for(i=0;i<count;i=i+1) begin
                advance_rng(); n=1+random_word[15:0]%192;
                advance_rng();
                case(i%5)
                    0:limit=n;
                    1:limit=n+1+random_word[7:0];
                    2:limit=9+random_word[7:0]%n;
                    3:limit=random_word[15:0];
                    default:limit=9;
                endcase
                send_packet(n,limit,1,0,random_word[23]);
            end
        end
    endtask

    integer i,fd;
    initial begin
        cycle_number=0; headers_in=0; headers_out=0; stream_in=0; stream_out=0;
        trunc_h=0; trunc_p=0; padded=0; full=0; stalled_h=0; stalled_b=0; flushed=0;
        sh_data=0; sb_data=0; sb_user=0; sb_last=0;
        random_word=32'h2c9e5f41;
        pause_or_reset(1,3);
        send_packet(73,73,0,0,0);
        send_packet(9,9,0,0,1);
        for(i=1;i<=8;i=i+1) send_packet(i,24,0,0,i[0]);
        send_packet(19,23,2,0,0);
        send_packet(15,15,0,0,1);
        send_packet(41,41,3,0,0);
        send_packet(18,9,3,0,1);
        send_packet(33,29,2,0,0);
        send_packet(21,12,0,0,1);
        for(i=0;i<=9;i=i+1) send_packet(17,i,1,0,i[0]);
        for(i=254;i<=257;i=i+1) send_packet(i,i,0,0,i[0]);
        pause_or_reset(0,4);
        send_packet(64,64,4,4,0);
        send_packet(64,64,4,8,0);
        send_packet(64,64,4,10,0);
        send_packet(64,9,4,16,0);
        random_cases(32'h459b72fc,32);
        pause_or_reset(0,9);
        if (used!=0 || header_pending || active || !can_take_header || flushed!=4 ||
            trunc_h<8 || trunc_p<10 || padded<3 || full<2 || stalled_h<5 || stalled_b<5)
            $fatal(1,"Coverage incomplete or unconsumed output");
        $display("UDP cycles=%0d ip_headers=%0d udp_headers=%0d input_bytes=%0d output_bytes=%0d h_err=%0d p_err=%0d padding=%0d full=%0d h_stall=%0d b_stall=%0d flush=%0d",
                 cycle_number,headers_in,headers_out,stream_in,stream_out,trunc_h,trunc_p,padded,full,stalled_h,stalled_b,flushed);
        fd=$fopen("result.txt","w");
        if (!fd) $fatal(1,"Missing receipt");
        $fdisplay(fd,"PASS");
        $fclose(fd);
        $finish;
    end
endmodule
