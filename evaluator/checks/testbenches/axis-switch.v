`timescale 1ns/1ps
module testbench;
    reg clk, rst;
    reg [127:0] s_axis_tdata;
    reg [15:0] s_axis_tkeep;
    reg [3:0] s_axis_tvalid, s_axis_tlast, s_axis_tuser;
    reg [11:0] s_axis_tdest;
    reg [3:0] m_axis_tready;
    wire [3:0] s_axis_tready, m_axis_tvalid, m_axis_tlast, m_axis_tdest, m_axis_tuser;
    wire [127:0] m_axis_tdata;
    wire [15:0] m_axis_tkeep;
    axis_switch dut (
        .clk(clk), .rst(rst),
        .s_axis_tdata(s_axis_tdata), .s_axis_tkeep(s_axis_tkeep),
        .s_axis_tvalid(s_axis_tvalid), .s_axis_tready(s_axis_tready),
        .s_axis_tdest(s_axis_tdest), .s_axis_tlast(s_axis_tlast), .s_axis_tuser(s_axis_tuser),
        .m_axis_tdata(m_axis_tdata), .m_axis_tkeep(m_axis_tkeep),
        .m_axis_tvalid(m_axis_tvalid), .m_axis_tready(m_axis_tready),
        .m_axis_tdest(m_axis_tdest), .m_axis_tlast(m_axis_tlast), .m_axis_tuser(m_axis_tuser)
    );

    // Predict arbitration from observed lane requests and completed frames.
    // The output scoreboard records accepted transactions only.
    integer owner[0:3], first[0:3], depth[0:3];
    reg [38:0] head[0:3], tail[0:3];
    reg [3:0] waiting, took;
    integer cycle, accepted, forwarded, flushed, frames, stalled, full, quad, conflicts;
    reg [15:0] paths, masks;
    reg [31:0] rnd;
    initial begin clk=0; forever #5 clk=~clk; end
    initial begin #250000; $fatal(1, "simulation watchdog"); end

    task advance_rng;
        begin
            rnd = rnd ^ (rnd << 13);
            rnd = rnd ^ (rnd >> 17);
            rnd = rnd ^ (rnd << 5);
        end
    endtask

    // Drivers change at negedge. Sample settled signals 1 ns before posedge.
    // No DUT hierarchy or internal signals are observed.
    task step;
        integer j, i, k, w, requests;
        reg [3:0] expected_take;
        reg [38:0] payload;
        begin
            #4;
            cycle=cycle+1;
            if (rst) begin
                took=0;
                waiting=0;
                for (j=0; j<4; j=j+1) begin
                    flushed=flushed+depth[j];
                    depth[j]=0;
                    owner[j]=-1;
                    first[j]=0;
                end
            end else begin
                if ((^m_axis_tvalid === 1'bx) || (^s_axis_tready === 1'bx))
                    $fatal(1,"edge %0d X/Z on output valid or input ready",cycle);
                expected_take=0;
                for (j=0; j<4; j=j+1) begin
                    if (m_axis_tvalid[j] !== (depth[j] != 0))
                        $fatal(1,"edge %0d out %0d valid=%b, outstanding beats=%0d",cycle,j,m_axis_tvalid[j],depth[j]);
                    if (depth[j] != 0) begin
                        payload={m_axis_tuser[j],m_axis_tlast[j],m_axis_tdest[j],
                                 m_axis_tkeep[j*4+:4],m_axis_tdata[j*32+:32]};
                        if (payload !== head[j])
                            $fatal(1,"edge %0d out %0d {user,last,dest,keep,data} got=%h wanted=%h",cycle,j,payload,head[j]);
                        if (!m_axis_tready[j]) stalled=stalled+1;
                    end
                    if (depth[j]==2) full=full+1;
                    if (owner[j]>=0 && depth[j]<2)
                        expected_take[owner[j]]=s_axis_tvalid[owner[j]];
                end
                took=s_axis_tvalid & s_axis_tready;
                if (took!==expected_take)
                    $fatal(1,"edge %0d input transfers got=%b wanted=%b valid=%b ready=%b",cycle,took,expected_take,s_axis_tvalid,s_axis_tready);
                if ((m_axis_tvalid & m_axis_tready)==4'hf) quad=quad+1;
                for (j=0; j<4; j=j+1) begin
                    if (m_axis_tready[j] && m_axis_tvalid[j]) begin
                        depth[j]=depth[j]-1;
                        head[j]=tail[j];
                        forwarded=forwarded+1;
                    end
                    i=owner[j];
                    if (i>=0 && took[i]) begin
                        if (s_axis_tdest[3*i+1+:2] !== j[1:0])
                            $fatal(1,"test driver changed an active route");
                        payload={s_axis_tuser[i],s_axis_tlast[i],s_axis_tdest[3*i],
                                 s_axis_tkeep[4*i+:4],s_axis_tdata[32*i+:32]};
                        if (depth[j]==0) head[j]=payload;
                        else tail[j]=payload;
                        depth[j]=depth[j]+1;
                        paths[4*i+j]=1;
                        masks[s_axis_tkeep[4*i+:4]]=1;
                        accepted=accepted+1;
                        if (s_axis_tlast[i]) begin
                            frames=frames+1;
                            first[j]=(i+1)%4;
                            owner[j]=-1;
                        end
                    end
                    // Eligible contenders were already waiting on the
                    // preceding rising edge. Skip any input completing now.
                    if (owner[j]<0) begin
                        requests=0;
                        for (k=0;k<4;k=k+1) begin
                            w=(first[j]+k)%4;
                            if (waiting[w] && s_axis_tvalid[w] && !took[w] &&
                                s_axis_tdest[w*3+1+:2] == j[1:0]) begin
                                if (!requests) owner[j]=w;
                                requests=requests+1;
                            end
                        end
                        if (requests>1) conflicts=conflicts+1;
                    end
                end
                waiting=s_axis_tvalid & ~took;
            end
            @(negedge clk);
        end
    endtask

    task reset_dut;
        input integer clocks;
        begin
            rst=1;
            s_axis_tdata=0; s_axis_tkeep=0; s_axis_tlast=0;
            s_axis_tdest=0; s_axis_tuser=0; s_axis_tvalid=0;
            m_axis_tready=0;
            repeat (clocks) step;
            rst=0;
        end
    endtask

    task drain;
        integer i;
        begin
            s_axis_tvalid=0;
            m_axis_tready=4'hf;
            repeat (5) step;
            for (i=0;i<4;i=i+1)
                if (depth[i]!=0 || owner[i]>=0) $fatal(1,"undrained output %0d",i);
            if (accepted != forwarded+flushed) $fatal(1,"transfer count mismatch");
        end
    endtask

    // Traffic patterns
    // 0   disjoint routes, full-rate long frames
    // 1   four-to-one, repeated short frames and wraparound
    // 2   random destinations, bubbles, random stalls and long frame locks
    // 3   block one output, check sustained flow on the independent outputs
    // 4   fill all output queues, reset with incomplete frames
    // 5   contended mixed frame lengths with long periodic downstream stalls
    task drive;
        input integer pattern;
        input integer route;
        input integer nframes;
        integer seqno[0:3], idx[0:3], len[0:3], dest[0:3];
        integer i, round, completed, old_quad, old_accepted;
        begin
            for (i=0;i<4;i=i+1) begin
                seqno[i]=0;
                idx[i]=0;
            end
            round=0; completed=0; old_quad=quad; old_accepted=accepted;
            while (completed<4*nframes && !(pattern==4 && round==12)) begin
                if (round>5000) $fatal(1,"pattern %0d made insufficient progress",pattern);
                for (i=0;i<4;i=i+1) begin
                    if (!s_axis_tvalid[i]) begin
                        advance_rng;
                        // Changing inactive data tests against illicit sampling.
                        s_axis_tdata[32*i+:32]=rnd;
                        s_axis_tdest[3*i+:3]=rnd[5:3];
                        s_axis_tlast[i]=rnd[17];
                        s_axis_tkeep[4*i+:4]=rnd[16:13];
                        s_axis_tuser[i]=rnd[2];
                        if (seqno[i]<nframes && ((pattern!=2 && pattern!=5) || rnd[1:0]!=0)) begin
                            s_axis_tvalid[i]=1;
                            if (idx[i]==0) begin
                                advance_rng;
                                case (pattern)
                                    0,3,4: begin len[i]=24; dest[i]=2*((route+i)%4)+rnd[0]; end
                                    1: begin len[i]=1; dest[i]=2*route+rnd[0]; end
                                    5: begin len[i]=1+(rnd[10:3]%11); dest[i]=2*route+rnd[0]; end
                                    default: begin len[i]=1+(rnd[10:3]%19); dest[i]=rnd[2:0]; end
                                endcase
                            end
                            advance_rng;
                            s_axis_tdest[3*i+:3]=dest[i][2:0];
                            s_axis_tlast[i]=(idx[i]+1==len[i]);
                            s_axis_tuser[i]=rnd[13];
                            s_axis_tkeep[4*i+:4]=(pattern==0) ? (idx[i]%16) : rnd[6:3];
                            advance_rng;
                            s_axis_tdata[32*i+:32]=rnd;
                            if (pattern==0 && idx[i]==0 && i==0) s_axis_tdata[32*i+:32]=0;
                            if (pattern==0 && idx[i]==1 && i==0) s_axis_tdata[32*i+:32]=32'hffffffff;
                        end
                    end
                end
                advance_rng;
                case (pattern)
                    2: m_axis_tready=rnd[3:0] | rnd[7:4];
                    3: m_axis_tready=(round<27) ? (4'hf ^ (1<<route)) : 4'hf;
                    4: m_axis_tready=0;
                    5: m_axis_tready=((round%43)<11) ? 4'h0 : rnd[3:0];
                    default: m_axis_tready=4'hf;
                endcase
                step;
                for (i=0;i<4;i=i+1) begin
                    if (took[i]) begin
                        s_axis_tvalid[i]=0;
                        idx[i]=idx[i]+1;
                        if (idx[i]==len[i]) begin
                            idx[i]=0;
                            seqno[i]=seqno[i]+1;
                            completed=completed+1;
                        end
                    end
                end
                round=round+1;
            end
            if (pattern==4) begin
                if (accepted-old_accepted!=8) $fatal(1,"in-flight reset case did not fill all queues");
                reset_dut(1);
            end
            drain;
            if (pattern==0 && quad-old_quad!=24*nframes) $fatal(1,"four-lane throughput failure");
        end
    endtask

    integer k, result;
    initial begin
        cycle=0; accepted=0; forwarded=0; flushed=0; frames=0;
        stalled=0; full=0; quad=0; conflicts=0; paths=0; masks=0;
        for (k=0;k<4;k=k+1) depth[k]=0;
        rnd=32'h931a62bf;
        reset_dut(3);
        for (k=0;k<4;k=k+1) drive(0,k,1);
        for (k=0;k<4;k=k+1) drive(1,k,6);
        drive(3,1,2);
        drive(4,0,1);
        drive(1,2,3);
        drive(5,2,3);
        drive(2,0,9);
        if (paths !== 16'hffff || masks !== 16'hffff || stalled<20 ||
            full<10 || conflicts<10 || quad<96 || flushed<8 || frames<100 ||
            forwarded<800 || accepted!=forwarded+flushed)
            $fatal(1,"insufficient test coverage");
        $display("Switch checks passed, edges=%0d input=%0d output=%0d discarded_on_reset=%0d frames=%0d stalls=%0d full=%0d contested=%0d four_outputs=%0d",
                 cycle,accepted,forwarded,flushed,frames,stalled,full,conflicts,quad);
        result=$fopen("result.txt","w");
        if (!result) $fatal(1,"cannot open validation receipt");
        $fdisplay(result,"PASS");
        $fclose(result);
        $finish;
    end
endmodule
