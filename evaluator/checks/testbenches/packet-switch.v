`timescale 1ns/1ps
module testbench;
    reg         clk;
    reg         rst;
    reg  [47:0] s_axil_awaddr;
    reg  [8:0]  s_axil_awprot;
    reg  [2:0]  s_axil_awvalid;
    wire [2:0]  s_axil_awready;
    reg  [95:0] s_axil_wdata;
    reg  [11:0] s_axil_wstrb;
    reg  [2:0]  s_axil_wvalid;
    wire [2:0]  s_axil_wready;
    wire [5:0]  s_axil_bresp;
    wire [2:0]  s_axil_bvalid;
    reg  [2:0]  s_axil_bready;
    reg  [47:0] s_axil_araddr;
    reg  [8:0]  s_axil_arprot;
    reg  [2:0]  s_axil_arvalid;
    wire [2:0]  s_axil_arready;
    wire [95:0] s_axil_rdata;
    wire [5:0]  s_axil_rresp;
    wire [2:0]  s_axil_rvalid;
    reg  [2:0]  s_axil_rready;
    wire [41:0] m_axil_awaddr;
    wire [8:0]  m_axil_awprot;
    wire [2:0]  m_axil_awvalid;
    reg  [2:0]  m_axil_awready;
    wire [95:0] m_axil_wdata;
    wire [11:0] m_axil_wstrb;
    wire [2:0]  m_axil_wvalid;
    reg  [2:0]  m_axil_wready;
    reg  [5:0]  m_axil_bresp;
    reg  [2:0]  m_axil_bvalid;
    wire [2:0]  m_axil_bready;
    wire [41:0] m_axil_araddr;
    wire [8:0]  m_axil_arprot;
    wire [2:0]  m_axil_arvalid;
    reg  [2:0]  m_axil_arready;
    reg  [95:0] m_axil_rdata;
    reg  [5:0]  m_axil_rresp;
    reg  [2:0]  m_axil_rvalid;
    wire [2:0]  m_axil_rready;
    packet_switch dut (.*);

    initial clk = 0;
    always #5 clk = ~clk;
    initial begin
        repeat (100000) @(posedge clk);
        $fatal(1, "Global timeout");
    end

    localparam RESET_BUSY=0, RATE=1, CONTENTION=2, WINDOW=3, SPLIT=4,
               BOUNDS=5, DELAYED=6, REPEAT_ADDR=7, TRAFFIC=8, SINGLE=9, B_STALL=10;
    localparam LIMIT=256;
    integer scenario, count, cycle, batches, total, decoded, blocked, turns;
    integer nwrite [0:2], nread [0:2];

    // Every plan entry has a unique ID 3*ordinal+source. The ID stays in
    // the testbench. Lookup uses payload and legal next entries, never time.
    reg [15:0] aw [0:3*LIMIT-1], ar [0:3*LIMIT-1];
    reg [2:0] ap [0:3*LIMIT-1], rp [0:3*LIMIT-1];
    reg [31:0] wd [0:3*LIMIT-1], rd [0:3*LIMIT-1];
    reg [3:0] ws [0:3*LIMIT-1];
    reg [1:0] br [0:3*LIMIT-1], rr [0:3*LIMIT-1];
    reg b_done [0:3*LIMIT-1], r_done [0:3*LIMIT-1];

    // Input and response handshakes per source and target.
    integer ia [0:2], iw [0:2], ir [0:2], ob [0:2], orsp [0:2];
    integer oa [0:2], ow [0:2], ore [0:2], ib [0:2], irsp [0:2];
    // Per-route request order. AW and W handshakes at a target can be
    // arbitrarily far apart, including W before AW.
    integer next_aw [0:2][0:2], next_w [0:2][0:2], next_ar [0:2][0:2];
    integer aq [0:2][0:3*LIMIT-1], wq [0:2][0:3*LIMIT-1], rq [0:2][0:3*LIMIT-1];
    integer given_aw [0:2], given_ar [0:2];
    reg [2:0] hold_ia, hold_iw, hold_ir, hold_ib, hold_irs;
    reg [2:0] hold_oa, hold_ow, hold_or, hold_ob, hold_ors;
    reg [16:0] old_aw [0:2], old_ar [0:2];
    reg [35:0] old_w [0:2];
    reg [1:0] old_b [0:2];
    reg [33:0] old_r [0:2];

    reg [31:0] state, flow_state;
    function automatic [31:0] advance(input [31:0] x);
        reg [31:0] v;
        begin
            v = x ^ (x << 13);
            v = v ^ (v >> 17);
            advance = v ^ (v << 5);
        end
    endfunction

    function automatic [15:0] boundary(input integer k);
        case (k % 8)
            0: boundary=16'h0000;
            1: boundary=16'h3fff;
            2: boundary=16'h4000;
            3: boundary=16'h7fff;
            4: boundary=16'h8000;
            5: boundary=16'hbfff;
            6: boundary=16'hc000;
            7: boundary=16'hffff;
        endcase
    endfunction

    task automatic plan(input integer mode, input integer length);
        integer s, k, id;
        reg [31:0] salt, x;
        begin
            scenario=mode;
            count=length;
            batches=batches+1;
            if (count > LIMIT) $fatal(1, "Plan too large");
            hold_ia=0; hold_iw=0; hold_ir=0; hold_ib=0; hold_irs=0;
            hold_oa=0; hold_ow=0; hold_or=0; hold_ob=0; hold_ors=0;
            state=advance(state);
            salt=state;
            flow_state=advance(salt);
            for (s=0; s<3; s=s+1) begin
                nwrite[s]=(mode==SINGLE && s!=0) ? 0 : length;
                nread[s]=(mode==B_STALL || (mode==SINGLE && s!=2)) ? 0 : length;
                ia[s]=0; iw[s]=0; ir[s]=0; ob[s]=0; orsp[s]=0;
                oa[s]=0; ow[s]=0; ore[s]=0; ib[s]=0; irsp[s]=0;
                given_aw[s]=0; given_ar[s]=0;
                for (k=0; k<3; k=k+1) begin
                    next_aw[s][k]=0; next_w[s][k]=0; next_ar[s][k]=0;
                end
                for (k=0; k<count; k=k+1) begin
                    id=3*k+s;
                    state=advance(state);
                    x=state;
                    aw[id]={x[1:0],14'b0} | ((id * (salt[13:0]|1) + salt[27:14]) & 16383);
                    ar[id]={x[3:2],14'b0} | ((id * (salt[30:17]|1) + salt[15:2]) & 16383);
                    ap[id]=x[6:4]; rp[id]=x[9:7];
                    wd[id]=salt + id*32'had3e39b5;
                    ws[id]=x[13:10]; rd[id]=advance(x ^ 32'ha7c563b1);
                    br[id]=x[15:14]; rr[id]=x[17:16];
                    b_done[id]=0; r_done[id]=0;
                    case (mode)
                        RESET_BUSY, RATE, WINDOW, SPLIT: begin
                            aw[id][15:14]=s; ar[id][15:14]=s;
                        end
                        B_STALL: begin
                            // One independent write per lane, each with a distinct target response.
                            aw[id][15:14]=s;
                            ws[id]=4'hf;
                            br[id]=s+1;
                        end
                        CONTENTION: begin
                            aw[id][15:14]=1; ar[id][15:14]=1;
                        end
                        BOUNDS: begin
                            aw[id]=boundary(k+s); ar[id]=boundary(k+2*s+1);
                            ap[id]=k; rp[id]=k+s; ws[id]=k;
                            // Keep otherwise coincident address tokens distinct.
                            ap[id][1:0]=s; rp[id][1:0]=s;
                            if (k==0 && s==0) wd[id]=0;
                            if (k==1 && s==0) wd[id]=32'hffff_ffff;
                        end
                        DELAYED: begin
                            if (k==0) aw[id][15:14]=3;
                        end
                        REPEAT_ADDR: begin
                            aw[id]={s[1:0],14'h321}; ar[id]={s[1:0],14'h321};
                            wd[id]=s; ap[id]=3; rp[id]=4; ws[id]=4'hf;
                        end
                        default: begin end
                    endcase
                    if (aw[id][15:14]==3) br[id]=2'b11;
                    if (ar[id][15:14]==3) begin
                        rr[id]=2'b11; rd[id]=0;
                    end
                end
            end
        end
    endtask

    // Drive only at falling edges. One PRNG step per lane per cycle gives
    // independent launch and ready choices without overrunning a stalled lane.
    task automatic drive;
        integer s, id;
        reg [31:0] x;
        reg randomize_flow;
        begin
            randomize_flow=(scenario>=BOUNDS && scenario!=B_STALL);
            for (s=0; s<3; s=s+1) begin
                flow_state=advance(flow_state);
                x=flow_state;
                s_axil_awvalid[s]=hold_ia[s] || (ia[s]<nwrite[s] && (!randomize_flow || |x[1:0]));
                s_axil_wvalid[s]=hold_iw[s] || (iw[s]<nwrite[s] && (!randomize_flow || |x[3:2]));
                s_axil_arvalid[s]=hold_ir[s] || (ir[s]<nread[s] && (!randomize_flow || |x[5:4]));
                if (scenario==DELAYED) begin
                    if (s==1 && cycle<24) s_axil_awvalid[s]=0;
                    if (s!=1 && cycle<24) s_axil_wvalid[s]=0;
                end
                if (s_axil_awvalid[s]) begin
                    id=3*ia[s]+s;
                    s_axil_awaddr[16*s+:16]=aw[id];
                    s_axil_awprot[3*s+:3]=ap[id];
                end else begin
                    s_axil_awaddr[16*s+:16]=x;
                    s_axil_awprot[3*s+:3]=x[23:21];
                end
                if (s_axil_wvalid[s]) begin
                    id=3*iw[s]+s;
                    s_axil_wdata[32*s+:32]=wd[id];
                    s_axil_wstrb[4*s+:4]=ws[id];
                end else begin
                    s_axil_wdata[32*s+:32]=x;
                    s_axil_wstrb[4*s+:4]=x[15:12];
                end
                if (s_axil_arvalid[s]) begin
                    id=3*ir[s]+s;
                    s_axil_araddr[16*s+:16]=ar[id];
                    s_axil_arprot[3*s+:3]=rp[id];
                end else begin
                    s_axil_araddr[16*s+:16]=x[31:16];
                    s_axil_arprot[3*s+:3]=x[12:10];
                end
                s_axil_bready[s]=!randomize_flow || x[6];
                s_axil_rready[s]=!randomize_flow || x[7];
                m_axil_awready[s]=!randomize_flow || x[8];
                m_axil_wready[s]=!randomize_flow || x[9];
                m_axil_arready[s]=!randomize_flow || x[10];
                if (scenario==B_STALL && cycle<40) s_axil_bready[s]=0;
                if (scenario==SPLIT && cycle<60) begin
                    if (s==0) begin m_axil_awready[s]=0; m_axil_arready[s]=0; end
                    if (s==1) begin m_axil_wready[s]=0; s_axil_rready[s]=0; end
                end
                if (scenario==TRAFFIC) begin
                    if ((cycle+s*19)%103<18) s_axil_bready[s]=0;
                    if ((cycle+s*23)%131<26) s_axil_rready[s]=0;
                    if ((cycle+s*17)%83<20) m_axil_arready[s]=0;
                    if ((cycle+s*11)%97<15) m_axil_wready[s]=0;
                    if ((cycle+s*13)%79<12) m_axil_awready[s]=0;
                end
                if (scenario==RESET_BUSY) begin
                    s_axil_bready[s]=0; s_axil_rready[s]=0;
                    if (s==1) begin m_axil_awready[s]=0; m_axil_arready[s]=0; end
                end

                // In-order targets reply to accepted commands only. Return
                // arbitrary data even on a target-generated error.
                m_axil_bvalid[s]=hold_ib[s] || (ib[s]<oa[s] && ib[s]<ow[s] && (!randomize_flow || x[11]));
                m_axil_rvalid[s]=hold_irs[s] || (irsp[s]<ore[s] && (!randomize_flow || x[12]));
                if (scenario==WINDOW && cycle<48) begin
                    m_axil_bvalid[s]=0; m_axil_rvalid[s]=0;
                end
                if (m_axil_bvalid[s])
                    m_axil_bresp[2*s+:2]=br[aq[s][ib[s]]];
                else m_axil_bresp[2*s+:2]=x[25:24];
                if (m_axil_rvalid[s]) begin
                    id=rq[s][irsp[s]];
                    m_axil_rdata[32*s+:32]=rd[id];
                    m_axil_rresp[2*s+:2]=rr[id];
                end else begin
                    m_axil_rdata[32*s+:32]=~x;
                    m_axil_rresp[2*s+:2]=x[27:26];
                end
            end
        end
    endtask

    task automatic check_hold(input integer p);
        reg [16:0] a, r;
        reg [35:0] w;
        reg [33:0] data;
        reg [1:0] b;
        begin
            a={m_axil_awaddr[p*14+:14],m_axil_awprot[p*3+:3]};
            r={m_axil_araddr[p*14+:14],m_axil_arprot[p*3+:3]};
            w={m_axil_wdata[p*32+:32],m_axil_wstrb[p*4+:4]};
            b=s_axil_bresp[p*2+:2];
            data={s_axil_rdata[p*32+:32],s_axil_rresp[p*2+:2]};
            if (hold_oa[p] && (!m_axil_awvalid[p] || old_aw[p]!==a)) $fatal(1,"AW changed while stalled");
            if (hold_or[p] && (!m_axil_arvalid[p] || old_ar[p]!==r)) $fatal(1,"AR changed while stalled");
            if (hold_ow[p] && (!m_axil_wvalid[p] || old_w[p]!==w)) $fatal(1,"W changed while stalled");
            if (hold_ob[p] && (!s_axil_bvalid[p] || old_b[p]!==b)) $fatal(1,"B changed while stalled");
            if (hold_ors[p] && (!s_axil_rvalid[p] || old_r[p]!==data)) $fatal(1,"R changed while stalled");
            old_aw[p]=a; old_ar[p]=r; old_w[p]=w; old_b[p]=b; old_r[p]=data;
            hold_oa[p]=m_axil_awvalid[p] && !m_axil_awready[p];
            hold_ow[p]=m_axil_wvalid[p] && !m_axil_wready[p];
            hold_or[p]=m_axil_arvalid[p] && !m_axil_arready[p];
            hold_ob[p]=s_axil_bvalid[p] && !s_axil_bready[p];
            hold_ors[p]=s_axil_rvalid[p] && !s_axil_rready[p];
            if (hold_oa[p] || hold_ow[p] || hold_or[p] || hold_ob[p] || hold_ors[p])
                blocked=blocked+1;
        end
    endtask

    // For each target find the first outstanding command to it from each
    // source. The switch may choose any of the matching eligible sources.
    task automatic request(input integer p, input integer channel);
        integer s, k, id, matched, limit, cursor;
        reg [15:0] a;
        begin
            matched=-1;
            for (s=0; s<3; s=s+1) begin
                case (channel)
                    0: begin cursor=next_aw[p][s]; limit=ia[s]; end
                    1: begin cursor=next_w[p][s]; limit=ia[s]<iw[s] ? ia[s] : iw[s]; end
                    2: begin cursor=next_ar[p][s]; limit=ir[s]; end
                endcase
                k=cursor;
                while (k<limit) begin
                    id=3*k+s;
                    a=(channel==2) ? ar[id] : aw[id];
                    if (a[15:14]==p) begin
                        case (channel)
                            0: if ({a[13:0],ap[id]}===old_aw[p]) matched=id;
                            1: if ({wd[id],ws[id]}===old_w[p]) matched=id;
                            2: if ({a[13:0],rp[id]}===old_ar[p]) matched=id;
                        endcase
                        k=limit;
                    end else k=k+1;
                end
            end
            if (matched<0)
                $fatal(1,"Unexpected request batch %0d cycle %0d target %0d channel %0d (0 AW 1 W 2 AR)",batches,cycle,p,channel);
            s=matched%3;
            k=matched/3;
            if (channel==0 && m_axil_awready[p]) begin
                if (oa[p]<ow[p] && wq[p][oa[p]]!==matched) $fatal(1,"AW/W owner mismatch");
                next_aw[p][s]=k+1;
                given_aw[s]=given_aw[s]+1;
                aq[p][oa[p]]=matched;
                oa[p]=oa[p]+1;
            end
            if (channel==1 && m_axil_wready[p]) begin
                if (ow[p]<oa[p] && aq[p][ow[p]]!==matched) $fatal(1,"W/AW owner mismatch");
                next_w[p][s]=k+1;
                wq[p][ow[p]]=matched;
                ow[p]=ow[p]+1;
            end
            if (channel==2 && m_axil_arready[p]) begin
                next_ar[p][s]=k+1;
                given_ar[s]=given_ar[s]+1;
                rq[p][ore[p]]=matched;
                ore[p]=ore[p]+1;
            end
        end
    endtask

    task automatic response(input integer s);
        integer id;
        begin
            if (s_axil_bvalid[s]) begin
                id=3*ob[s]+s;
                if (ob[s]>=ia[s] || ob[s]>=iw[s])
                    $fatal(1,"B before AW and W or duplicate, batch %0d cycle %0d source %0d",batches,cycle,s);
                if (aw[id][15:14]!=3 && !b_done[id])
                    $fatal(1,"Premature B batch %0d id %0d",batches,id);
                if (old_b[s]!==br[id]) $fatal(1,"Bad B batch %0d id %0d",batches,id);
                if (s_axil_bready[s]) begin
                    ob[s]=ob[s]+1;
                    total=total+1;
                    if (aw[id][15:14]==3) decoded=decoded+1;
                end
            end
            if (s_axil_rvalid[s]) begin
                id=3*orsp[s]+s;
                if (orsp[s]>=ir[s]) $fatal(1,"R before AR or duplicate batch %0d id %0d",batches,id);
                if (ar[id][15:14]!=3 && !r_done[id])
                    $fatal(1,"Premature R batch %0d id %0d",batches,id);
                if (old_r[s]!=={rd[id],rr[id]}) $fatal(1,"Bad R batch %0d id %0d",batches,id);
                if (s_axil_rready[s]) begin
                    orsp[s]=orsp[s]+1;
                    total=total+1;
                    if (ar[id][15:14]==3) decoded=decoded+1;
                end
            end
        end
    endtask

    task automatic sample_edge;
        integer p, s;
        begin
            if ((^{m_axil_awvalid,m_axil_wvalid,m_axil_arvalid,m_axil_bready,m_axil_rready,
                   s_axil_bvalid,s_axil_rvalid,s_axil_awready,s_axil_wready,s_axil_arready})===1'bx)
                $fatal(1,"Unknown control batch %0d cycle %0d",batches,cycle);
            // No same-edge bypass. Validate all outputs before retiring inputs.
            for (p=0; p<3; p=p+1) begin
                check_hold(p);
                if (m_axil_awvalid[p]) request(p,0);
                if (m_axil_wvalid[p]) request(p,1);
                if (m_axil_arvalid[p]) request(p,2);
                response(p);
            end
            hold_ia=s_axil_awvalid & ~s_axil_awready;
            hold_iw=s_axil_wvalid & ~s_axil_wready;
            hold_ir=s_axil_arvalid & ~s_axil_arready;
            hold_ib=m_axil_bvalid & ~m_axil_bready;
            hold_irs=m_axil_rvalid & ~m_axil_rready;
            for (p=0; p<3; p=p+1) begin
                if (s_axil_awvalid[p] && s_axil_awready[p]) ia[p]=ia[p]+1;
                if (s_axil_wvalid[p] && s_axil_wready[p]) iw[p]=iw[p]+1;
                if (s_axil_arvalid[p] && s_axil_arready[p]) ir[p]=ir[p]+1;
                if (m_axil_bvalid[p] && m_axil_bready[p]) begin
                    b_done[aq[p][ib[p]]]=1;
                    ib[p]=ib[p]+1;
                end
                if (m_axil_rvalid[p] && m_axil_rready[p]) begin
                    r_done[rq[p][irsp[p]]]=1;
                    irsp[p]=irsp[p]+1;
                end
                // By edge 32 each source must already see its first B. The
                // normal stalled-output check holds it through edge 41.
                if (scenario==B_STALL && cycle==31 && s_axil_bvalid[p]!==1'b1)
                    $fatal(1,"BVALID withheld while BREADY low on source %0d",p);
                if (scenario==WINDOW && cycle==47 && (oa[p]<4 || ow[p]<4 || ore[p]<4))
                    $fatal(1,"Insufficient in-flight traffic on target %0d",p);
                if (scenario==SPLIT && cycle==59 &&
                    (!m_axil_awvalid[0] || !m_axil_arvalid[0] || !m_axil_wvalid[1] || !s_axil_rvalid[1]))
                    $fatal(1,"VALID withheld while READY low");
                if (scenario==SPLIT && cycle==59 && p==2 && (ob[p]<6 || orsp[p]<6))
                    $fatal(1,"Independent route blocked");
                if (scenario==CONTENTION)
                    for (s=0; s<3; s=s+1)
                        if (given_aw[p]>given_aw[s]+4 || given_ar[p]>given_ar[s]+4)
                            $fatal(1,"Unfair address arbitration");
            end
            turns=turns+1;
        end
    endtask

    task automatic reset_switch(input integer edges);
        begin
            @(negedge clk);
            rst=1;
            s_axil_awaddr=0; s_axil_awprot=0; s_axil_awvalid=0;
            s_axil_wdata=0; s_axil_wstrb=0; s_axil_wvalid=0;
            s_axil_araddr=0; s_axil_arprot=0; s_axil_arvalid=0;
            s_axil_bready=0; s_axil_rready=0;
            m_axil_awready=0; m_axil_wready=0; m_axil_arready=0;
            m_axil_bresp=0; m_axil_bvalid=0;
            m_axil_rdata=0; m_axil_rresp=0; m_axil_rvalid=0;
            repeat (edges) begin
                @(posedge clk); #1;
                if ({m_axil_awvalid,m_axil_wvalid,m_axil_arvalid,s_axil_rvalid,s_axil_bvalid}!==15'b0)
                    $fatal(1,"Reset failed");
            end
        end
    endtask

    task automatic run_batch(input integer mode, input integer length, input integer budget);
        integer p, finished, idle;
        begin
            plan(mode,length);
            finished=0;
            idle=0;
            cycle=0;
            while (idle<12 && cycle<budget+12) begin
                @(negedge clk);
                rst=0;
                drive();
                #4;
                sample_edge();
                @(posedge clk);
                cycle=cycle+1;
                if (mode==RESET_BUSY && cycle==20) idle=12;
                else if (finished) idle=idle+1;
                else begin
                    finished=1;
                    for (p=0; p<3; p=p+1)
                        if (ob[p]!=nwrite[p] || orsp[p]!=nread[p] ||
                            ib[p]!=oa[p] || ib[p]!=ow[p] || irsp[p]!=ore[p]) finished=0;
                    if (!finished && cycle>=budget)
                        $fatal(1,"Timeout batch %0d mode %0d budget %0d B %0d/%0d/%0d R %0d/%0d/%0d",
                            batches,mode,budget,ob[0],ob[1],ob[2],orsp[0],orsp[1],orsp[2]);
                end
            end
        end
    endtask

    integer fd, j;
    initial begin
        rst=1;
        state=32'hc164a2ed;
        batches=0; total=0; decoded=0; blocked=0; turns=0;
        reset_switch(3);
        run_batch(RESET_BUSY,24,64);
        reset_switch(1);
        run_batch(RATE,24,144);
        run_batch(CONTENTION,24,384);
        run_batch(WINDOW,16,192);
        run_batch(SPLIT,16,240);
        run_batch(BOUNDS,32,1536);
        run_batch(DELAYED,20,1152);
        run_batch(REPEAT_ADDR,20,1152);
        run_batch(SINGLE,36,1792);
        run_batch(TRAFFIC,96,4608);
        run_batch(B_STALL,1,41);
        $display("packet_switch batches=%0d active_cycles=%0d responses=%0d local_errors=%0d stalled_port_cycles=%0d",
                  batches,turns,total,decoded,blocked);
        fd=$fopen("result.txt","w");
        if (fd==0) $fatal(1,"Cannot write result");
        $fwrite(fd,"PASS");
        $fclose(fd);
        $finish;
    end
endmodule
