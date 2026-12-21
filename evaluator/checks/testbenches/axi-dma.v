`timescale 1ns/1ps
module testbench;
    reg         clk;
    reg         rst;
    reg         read_enable;
    reg         write_enable;
    reg  [13:0] s_axis_read_desc_addr;
    reg  [15:0] s_axis_read_desc_len;
    reg  [7:0]  s_axis_read_desc_tag;
    reg         s_axis_read_desc_user;
    reg         s_axis_read_desc_valid;
    wire        s_axis_read_desc_ready;
    wire [7:0]  m_axis_read_desc_status_tag;
    wire [1:0]  m_axis_read_desc_status_error;
    wire        m_axis_read_desc_status_valid;
    wire [31:0] m_axis_read_data_tdata;
    wire [3:0]  m_axis_read_data_tkeep;
    wire        m_axis_read_data_tvalid;
    reg         m_axis_read_data_tready;
    wire        m_axis_read_data_tlast;
    wire        m_axis_read_data_tuser;
    reg  [13:0] s_axis_write_desc_addr;
    reg  [15:0] s_axis_write_desc_len;
    reg  [7:0]  s_axis_write_desc_tag;
    reg         s_axis_write_desc_valid;
    wire        s_axis_write_desc_ready;
    wire [15:0] m_axis_write_desc_status_len;
    wire [7:0]  m_axis_write_desc_status_tag;
    wire        m_axis_write_desc_status_user;
    wire [1:0]  m_axis_write_desc_status_error;
    wire        m_axis_write_desc_status_valid;
    reg  [31:0] s_axis_write_data_tdata;
    reg  [3:0]  s_axis_write_data_tkeep;
    reg         s_axis_write_data_tvalid;
    wire        s_axis_write_data_tready;
    reg         s_axis_write_data_tlast;
    reg         s_axis_write_data_tuser;
    wire [13:0] m_axi_awaddr;
    wire [3:0]  m_axi_awlen;
    wire        m_axi_awvalid;
    reg         m_axi_awready;
    wire [31:0] m_axi_wdata;
    wire [3:0]  m_axi_wstrb;
    wire        m_axi_wlast;
    wire        m_axi_wvalid;
    reg         m_axi_wready;
    reg  [1:0]  m_axi_bresp;
    reg         m_axi_bvalid;
    wire        m_axi_bready;
    wire [13:0] m_axi_araddr;
    wire [3:0]  m_axi_arlen;
    wire        m_axi_arvalid;
    reg         m_axi_arready;
    reg  [31:0] m_axi_rdata;
    reg  [1:0]  m_axi_rresp;
    reg         m_axi_rvalid;
    wire        m_axi_rready;
    axi_dma dut (.*);
    initial clk = 0;
    always #5 clk = ~clk;

    // External memory and independent byte-write oracle. All addresses on
    // the pin interface count 32-bit words. Descriptor lengths count bytes.
    reg [31:0] mem [0:16383], shadow [0:16383];
    reg [31:0] src [0:16415], payload [0:16415], received [0:16415];
    reg [3:0] sk [0:16415], rk [0:16415], wk [0:16415], strobe [0:16415];
    reg sl [0:16415], rl [0:16415], wl [0:16415], su [0:16415];
    reg [1:0] resp [0:16415], bcode [0:1100];
    integer rdesc [0:16415], wdesc [0:16415], sdesc [0:16415], dependency [0:16415];
    integer arbase [0:1100], awbase [0:1100], arnum [0:1100], awnum [0:1100];
    integer ar_owner [0:1100], aw_owner [0:1100], wbase [0:16415], rbase [0:16415];
    reg end_b [0:1100];
    integer raddr [0:7], waddr [0:7], rbytes [0:7], limit [0:7], copied [0:7];
    reg [7:0] rtag [0:7], wtag [0:7];
    reg ruser [0:7], accepted_user [0:7];
    integer last_src [0:7];
    localparam integer WATCHDOG_CYCLES=400000;
    integer maximum_cycles, overlength;

    integer nr, nw, ar_n, aw_n, rx_n, tx_n, src_n;
    integer ari, awi, ri, wi, bi, si, ro, rdi, wdi, issued_r, issued_w, committed, ended;
    integer next_rd, next_wr, rstatus, wstatus, elapsed, batch, total;
    integer read_beats, write_beats, rbursts, wbursts, concurrent, stallout, pre_aw, bad_resp;
    integer first_r, first_w, first_s, first_o, peak_r, peak_w;
    reg [1:0] re, we;
    reg [31:0] rng, noise;
    reg hold_ar, hold_aw, hold_w, hold_o, hold_r, hold_b, hold_s;
    reg [17:0] old_ar, old_aw;
    reg [36:0] old_w;
    reg [37:0] old_o;
    reg [31:0] toss;
    integer j, k, phase, fd;
    initial begin
        #(10*WATCHDOG_CYCLES);
        $fatal(1,"wall-clock watchdog");
    end
    function automatic [31:0] mix(input [31:0] a);
        reg [31:0] x;
        begin
            x = a ^ (a << 13);
            x = x ^ (x >> 17);
            mix = x ^ (x << 5);
        end
    endfunction
    function automatic integer lesser(input integer a,input integer b);
        lesser = a < b ? a : b;
    endfunction
    function automatic [3:0] mask4(input integer remaining);
        mask4 = remaining <= 0 ? 0 : remaining >= 4 ? 15 : (1 << remaining)-1;
    endfunction

    task automatic clear_plan;
        begin
            nr=0; nw=0; ar_n=0; aw_n=0; rx_n=0; tx_n=0; src_n=0;
            batch=batch+1;
        end
    endtask

    // Construct ordered transactions by partitioning in *words*. The DUT's
    // storage, pipeline depth and choice of prefetch are not sampled here.
    task automatic plan_read(input integer address,input integer size,input integer faults);
        integer left, chunk, ix, a, beat;
        begin
            if (address<0 || size<=0 || size>65535 || 4*address+size>65536)
                $fatal(1,"invalid read setup");
            raddr[nr]=address; rbytes[nr]=size;
            rng=mix(rng); rtag[nr]=rng[7:0]; ruser[nr]=rng[12];
            a=address; left=(size+3)/4; beat=0;
            while (left>0) begin
                chunk=lesser(lesser(left,16),1024-(a%1024));
                arbase[ar_n]=a; arnum[ar_n]=chunk; ar_owner[ar_n]=nr;
                ar_n=ar_n+1;
                for (ix=0;ix<chunk;ix=ix+1) begin
                    rdesc[rx_n]=nr;
                    rk[rx_n]=mask4(size-4*beat);
                    rl[rx_n]=(left==1);
                    resp[rx_n]=0;
                    if (faults>0 && beat==0) resp[rx_n]=faults==2?3:2;
                    if (faults==3 && left==1) resp[rx_n]=3;
                    rx_n=rx_n+1; left=left-1; beat=beat+1; a=a+1;
                end
            end
            nr=nr+1;
        end
    endtask

    task automatic plan_write(input integer address,input integer cap,input integer frame,input integer faults);
        integer left, chunk, ix, a, beat, begin_s, burst;
        begin
            if (address<0 || frame<=0 || cap<=0 || cap>65535 || 4*address+cap>65536)
                $fatal(1,"invalid write setup");
            waddr[nw]=address; limit[nw]=cap; copied[nw]=lesser(cap,frame);
            rng=mix(rng); wtag[nw]=rng[26:19];
            last_src[nw]=src_n+(copied[nw]-1)/4;
            accepted_user[nw]=1'bx;
            begin_s=src_n;
            for (ix=0;ix<frame;ix=ix+4) begin
                rng=mix(rng); src[src_n]=rng;
                sk[src_n]=mask4(frame-ix); sl[src_n]=(ix+4>=frame);
                // In long frames, distinguish the beat containing the last
                // copied byte from both the first beat and discarded TLAST.
                su[src_n]=(frame>cap ? nw[0] : wtag[nw][2]) ^ (src_n!=last_src[nw]);
                sdesc[src_n]=nw; src_n=src_n+1;
            end
            if (last_src[nw]>begin_s && last_src[nw]<src_n-1) begin
                if (su[last_src[nw]]===su[begin_s] || su[last_src[nw]]===su[src_n-1])
                    $fatal(1,"TUSER coverage");
                overlength=overlength+1;
            end
            // Generate expected memory from source bytes, without using AW/W.
            for (ix=0;ix<copied[nw];ix=ix+1)
                shadow[address+ix/4][(ix%4)*8+:8]=src[begin_s+ix/4][(ix%4)*8+:8];
            a=address; left=(cap+3)/4; beat=0; burst=0;
            while (beat*4<copied[nw]) begin
                chunk=lesser(lesser(left,16),1024-(a%1024));
                awbase[aw_n]=a; awnum[aw_n]=chunk; aw_owner[aw_n]=nw;
                end_b[aw_n]=(beat+chunk)*4>=copied[nw];
                bcode[aw_n]=0;
                if (faults>0 && burst==0) bcode[aw_n]=(faults==2)?3:2;
                if (faults==3 && end_b[aw_n]) bcode[aw_n]=3;
                aw_n=aw_n+1; burst=burst+1;
                for(ix=0;ix<chunk;ix=ix+1) begin
                    wk[tx_n]=mask4(copied[nw]-4*beat);
                    dependency[tx_n]=lesser(begin_s+beat,src_n-1);
                    wdesc[tx_n]=nw;
                    wl[tx_n]=(ix==chunk-1);
                    tx_n=tx_n+1; beat=beat+1; a=a+1; left=left-1;
                end
            end
            nw=nw+1;
        end
    endtask

    task automatic idle_inputs;
        begin
            read_enable=0; write_enable=0;
            s_axis_read_desc_valid=0; s_axis_write_desc_valid=0;
            s_axis_read_desc_addr=0; s_axis_read_desc_len=0; s_axis_read_desc_tag=0;
            s_axis_read_desc_user=0; s_axis_write_desc_addr=0; s_axis_write_desc_len=0;
            s_axis_write_desc_tag=0; s_axis_write_data_tdata=0; s_axis_write_data_tkeep=0;
            s_axis_write_data_tlast=0; s_axis_write_data_tuser=0; s_axis_write_data_tvalid=0;
            m_axis_read_data_tready=0;
            m_axi_arready=0; m_axi_awready=0; m_axi_wready=0;
            m_axi_rvalid=0; m_axi_bvalid=0; m_axi_rdata=0; m_axi_rresp=0; m_axi_bresp=0;
        end
    endtask
    task automatic reset_bus;
        integer ix;
        begin
            @(negedge clk); rst=1; idle_inputs();
            repeat(3) begin
                @(posedge clk); #2;
                if ({m_axis_read_desc_status_valid,m_axis_write_desc_status_valid,
                    m_axis_read_data_tvalid,m_axi_arvalid,m_axi_awvalid,m_axi_wvalid,
                    s_axis_read_desc_ready,s_axis_write_desc_ready} !== 8'h00)
                    $fatal(1,"reset did not flush outstanding work");
            end
            // Completed memory writes survive coordinated reset.
            for(ix=0;ix<16384;ix=ix+1) shadow[ix]=mem[ix];
        end
    endtask

    // Prepare source and sink inputs on falling edges. Every offered item
    // remains stable until the corresponding channel transfers it.
    task automatic drive(input integer mode);
        reg fast;
        begin
            fast=(mode==0 || mode==5);
            noise=mix(noise); toss=noise;
            rst=0;
            read_enable=(elapsed>=((mode==4)?7:3));
            write_enable=(elapsed>=((mode==1)?7:3));
            s_axis_read_desc_valid=(rdi<nr && elapsed>0);
            s_axis_write_desc_valid=(wdi<nw && elapsed>0);
            s_axis_read_desc_addr=(rdi<nr)?raddr[rdi]:toss[13:0];
            s_axis_read_desc_len=(rdi<nr)?rbytes[rdi]:toss[15:0];
            s_axis_read_desc_tag=(rdi<nr)?rtag[rdi]:toss[7:0];
            s_axis_read_desc_user=(rdi<nr)?ruser[rdi]:toss[15];
            s_axis_write_desc_addr=(wdi<nw)?waddr[wdi]:toss[21:8];
            s_axis_write_desc_len=(wdi<nw)?limit[wdi]:toss[31:16];
            s_axis_write_desc_tag=(wdi<nw)?wtag[wdi]:toss[19:12];
            s_axis_write_data_tvalid=(si<src_n) && (sdesc[si]<wdi) && (hold_s || fast || |toss[1:0]);
            s_axis_write_data_tdata=s_axis_write_data_tvalid?src[si]:toss;
            s_axis_write_data_tkeep=s_axis_write_data_tvalid?sk[si]:toss[15:12];
            s_axis_write_data_tlast=s_axis_write_data_tvalid?sl[si]:toss[22];
            s_axis_write_data_tuser=s_axis_write_data_tvalid?su[si]:toss[12];
            m_axi_arready=fast || (|toss[3:2] && (mode!=1 || elapsed>=14));
            m_axi_awready=fast || (|toss[5:4] && (mode!=1 || elapsed>=23));
            m_axi_wready=mode==5 ? elapsed>=54 : fast || (|toss[7:6] && (mode!=2 || elapsed>=54));
            m_axis_read_data_tready=mode==5 ? elapsed>=68 : fast || (|toss[9:8] && (mode!=2 || elapsed>=68));
            m_axi_rvalid=(ri<issued_r) && (hold_r || fast || |toss[11:10]);
            m_axi_rdata=m_axi_rvalid?mem[rbase[ri]]:toss;
            m_axi_rresp=m_axi_rvalid?resp[ri]:toss[18:17];
            m_axi_bvalid=(bi<ended && bi<awi) && (hold_b || fast || (|toss[15:14] && (mode!=3 || elapsed>=120)));
            m_axi_bresp=m_axi_bvalid?bcode[bi]:toss[27:26];
        end
    endtask

    task automatic observe(input integer mode);
        integer ix, lane;
        begin
            total=total+1;
            if ((^{s_axis_read_desc_ready,s_axis_write_desc_ready,m_axis_read_desc_status_valid,
                   m_axis_write_desc_status_valid,s_axis_write_data_tready,m_axis_read_data_tvalid,
                   m_axi_awvalid,m_axi_wvalid,m_axi_arvalid,m_axi_rready,m_axi_bready})===1'bx)
                $fatal(1,"batch %0d edge %0d X/Z control",batch,elapsed);
            if (hold_ar && (!m_axi_arvalid || {m_axi_araddr,m_axi_arlen}!==old_ar)) $fatal(1,"AR stalled");
            if (hold_aw && (!m_axi_awvalid || {m_axi_awaddr,m_axi_awlen}!==old_aw)) $fatal(1,"AW stalled");
            if (hold_w && (!m_axi_wvalid || {m_axi_wdata,m_axi_wstrb,m_axi_wlast}!==old_w)) $fatal(1,"W stalled");
            if (hold_o && (!m_axis_read_data_tvalid ||
                {m_axis_read_data_tdata,m_axis_read_data_tkeep,m_axis_read_data_tlast,m_axis_read_data_tuser}!==old_o))
                $fatal(1,"read stream stalled");
            hold_ar=m_axi_arvalid && !m_axi_arready;
            hold_aw=m_axi_awvalid && !m_axi_awready;
            hold_w=m_axi_wvalid && !m_axi_wready;
            hold_o=m_axis_read_data_tvalid && !m_axis_read_data_tready;
            hold_r=m_axi_rvalid && !m_axi_rready;
            hold_b=m_axi_bvalid && !m_axi_bready;
            hold_s=s_axis_write_data_tvalid && !s_axis_write_data_tready;
            old_ar={m_axi_araddr,m_axi_arlen};
            old_aw={m_axi_awaddr,m_axi_awlen};
            old_w={m_axi_wdata,m_axi_wstrb,m_axi_wlast};
            old_o={m_axis_read_data_tdata,m_axis_read_data_tkeep,m_axis_read_data_tlast,m_axis_read_data_tuser};
            if (hold_ar || hold_aw || hold_w || hold_o) stallout=stallout+1;

            if (m_axis_read_desc_status_valid !== (next_rd>=0)) $fatal(1,"batch %0d cycle %0d read completion timing",batch,elapsed);
            if (next_rd>=0) begin
                if (m_axis_read_desc_status_tag!==rtag[next_rd] || m_axis_read_desc_status_error!==re)
                    $fatal(1,"read tag/response for %0d",next_rd);
                rstatus=rstatus+1; re=0; next_rd=-1;
            end
            if (m_axis_write_desc_status_valid !== (next_wr>=0)) $fatal(1,"batch %0d cycle %0d write completion timing",batch,elapsed);
            if (next_wr>=0) begin
                if (m_axis_write_desc_status_tag!==wtag[next_wr] || m_axis_write_desc_status_error!==we ||
                    m_axis_write_desc_status_len!==copied[next_wr][15:0] ||
                    (accepted_user[next_wr]===1'bx) ||
                    m_axis_write_desc_status_user!==accepted_user[next_wr])
                    $fatal(1,"batch %0d descriptor %0d write status tag=%h error=%h count=%d user=%b",batch,next_wr,
                        m_axis_write_desc_status_tag,m_axis_write_desc_status_error,
                        m_axis_write_desc_status_len,m_axis_write_desc_status_user);
                wstatus=wstatus+1; we=0; next_wr=-1;
            end
            if (s_axis_read_desc_valid && s_axis_read_desc_ready) begin
                if (!read_enable) $fatal(1,"accepted disabled read");
                rdi=rdi+1;
            end
            if (s_axis_write_desc_valid && s_axis_write_desc_ready) begin
                if (!write_enable) $fatal(1,"accepted disabled write");
                wdi=wdi+1;
            end
            if (s_axis_write_data_tvalid && s_axis_write_data_tready) begin
                if (si==last_src[sdesc[si]]) accepted_user[sdesc[si]]=s_axis_write_data_tuser;
                if (first_s<0) first_s=elapsed;
                if (mode==0 && elapsed!=first_s+si) $fatal(1,"write intake throughput");
                si=si+1;
            end
            if (m_axi_arvalid) begin
                if (ari>=ar_n || ar_owner[ari]>=rdi || m_axi_araddr!==arbase[ari][13:0] ||
                    m_axi_arlen!==(arnum[ari]-1))
                    $fatal(1,"batch %0d unexpected AR %0d addr=%h len=%h",batch,ari,m_axi_araddr,m_axi_arlen);
                if (m_axi_arready) begin
                    for (ix=0;ix<=m_axi_arlen;ix=ix+1) begin
                        rbase[issued_r]=m_axi_araddr+ix;
                        issued_r=issued_r+1;
                    end
                    ari=ari+1; rbursts=rbursts+1;
                end
            end
            if (m_axi_awvalid) begin
                if (awi>=aw_n || aw_owner[awi]>=wdi || m_axi_awaddr!==awbase[awi][13:0] ||
                    m_axi_awlen!==(awnum[awi]-1))
                    $fatal(1,"batch %0d unexpected AW %0d addr=%h len=%h",batch,awi,m_axi_awaddr,m_axi_awlen);
                if (m_axi_awready) begin
                    for (ix=0;ix<=m_axi_awlen;ix=ix+1) begin
                        wbase[issued_w]=m_axi_awaddr+ix;
                        issued_w=issued_w+1;
                    end
                    awi=awi+1; wbursts=wbursts+1;
                end
            end
            if (m_axi_rvalid && m_axi_rready) begin
                if (first_r<0) first_r=elapsed;
                if (mode==0 && elapsed!=first_r+ri) $fatal(1,"read intake throughput");
                if (m_axi_rresp[1]) begin re=m_axi_rresp; bad_resp=bad_resp+1; end
                if (rl[ri]) next_rd=rdesc[ri];
                payload[ri]=m_axi_rdata;
                ri=ri+1; read_beats=read_beats+1;
            end
            if (m_axis_read_data_tvalid) begin
                if (ro>=ri || m_axis_read_data_tkeep!==rk[ro] ||
                    m_axis_read_data_tlast!==rl[ro] || m_axis_read_data_tuser!==ruser[rdesc[ro]])
                    $fatal(1,"batch %0d edge %0d read metadata beat %0d",batch,elapsed,ro);
                for (lane=0;lane<4;lane=lane+1)
                    if (rk[ro][lane] && m_axis_read_data_tdata[lane*8+:8]!==payload[ro][lane*8+:8])
                        $fatal(1,"read byte mismatch word %0d lane %0d",ro,lane);
                if (m_axis_read_data_tready) begin
                    if (first_o<0) first_o=elapsed;
                    if (mode==0 && elapsed!=first_o+ro) $fatal(1,"read delivery throughput");
                    ro=ro+1;
                end
            end
            if (m_axi_wvalid) begin
                if (wi>=tx_n || dependency[wi]>=si || wdesc[wi]>=wdi ||
                    m_axi_wstrb!==wk[wi] || m_axi_wlast!==wl[wi])
                    $fatal(1,"batch %0d edge %0d write metadata beat %0d strb=%h last=%b",batch,elapsed,wi,m_axi_wstrb,m_axi_wlast);
                for (lane=0;lane<4;lane=lane+1)
                    if (wk[wi][lane] && m_axi_wdata[lane*8+:8]!==src[dependency[wi]][lane*8+:8])
                        $fatal(1,"write byte mismatch word %0d lane %0d",wi,lane);
                if (m_axi_wready) begin
                    if (first_w<0) first_w=elapsed;
                    if (mode==0 && elapsed!=first_w+wi) $fatal(1,"write delivery throughput");
                    if (wi>=issued_w) pre_aw=pre_aw+1;
                    received[wi]=m_axi_wdata; strobe[wi]=m_axi_wstrb;
                    if (m_axi_wlast) ended=ended+1;
                    wi=wi+1; write_beats=write_beats+1;
                end
            end
            while (committed<wi && committed<issued_w) begin
                for(lane=0;lane<4;lane=lane+1)
                    if(strobe[committed][lane])
                        mem[wbase[committed]][lane*8+:8]=received[committed][lane*8+:8];
                committed=committed+1;
            end
            if (m_axi_bvalid && m_axi_bready) begin
                if (m_axi_bresp[1]) begin we=m_axi_bresp; bad_resp=bad_resp+1; end
                if (end_b[bi]) next_wr=aw_owner[bi];
                bi=bi+1;
            end
            if (m_axi_wvalid && m_axi_wready && m_axi_rvalid && m_axi_rready)
                concurrent=concurrent+1;
            if (mode==5 && elapsed==53 && si<16) $fatal(1,"write intake capacity");
            if (mode==5 && elapsed==67 && ri<16) $fatal(1,"read intake capacity");
            if (ri-ro>peak_r) peak_r=ri-ro;
            if (si-wi>peak_w) peak_w=si-wi;
        end
    endtask

    task automatic exercise(input integer mode,input integer reset_after);
        integer budget,done,ix;
        begin
            ari=0; awi=0; ri=0; wi=0; bi=0; si=0; ro=0; rdi=0; wdi=0;
            issued_r=0; issued_w=0; committed=0; ended=0;
            next_rd=-1; next_wr=-1; re=0; we=0; rstatus=0; wstatus=0;
            hold_ar=0; hold_aw=0; hold_w=0; hold_o=0; hold_r=0; hold_b=0; hold_s=0;
            first_r=-1; first_w=-1; first_s=-1; first_o=-1;
            elapsed=0; done=0; peak_r=0; peak_w=0;
            // Descriptor/data randomization must not depend on DUT latency.
            noise=mix(32'hdc691d2a ^ batch);
            budget=256+8*(rx_n+tx_n+src_n);
            // Conservatively charge the full per-round limit, even for
            // performance-limited and intentionally interrupted rounds.
            maximum_cycles=maximum_cycles+budget;
            if (maximum_cycles>=WATCHDOG_CYCLES)
                $fatal(1,"invalid checker budget %0d",maximum_cycles);
            while(done<8 && (reset_after==0 || elapsed<reset_after)) begin
                @(negedge clk); drive(mode);
                @(posedge clk); observe(mode);
                if (rstatus==nr && wstatus==nw && ro==rx_n && si==src_n &&
                    committed==tx_n && ari==ar_n && awi==aw_n && bi==aw_n)
                    done=done+1;
                elapsed=elapsed+1;
                if (elapsed>budget)
                    $fatal(1,"batch %0d timeout rd=%0d wr=%0d R=%0d out=%0d in=%0d W=%0d B=%0d",batch,rdi,wdi,ri,ro,si,wi,bi);
            end
            if (reset_after>0) begin
                reset_bus();
            end else begin
                for (ix=0;ix<16384;ix=ix+1)
                    if (mem[ix]!==shadow[ix]) $fatal(1,"RAM side effect word %0d",ix);
                if (mode==0 && (first_o>15 || first_w>15 || elapsed>43))
                    $fatal(1,"full-duplex latency %0d/%0d total=%0d",first_o,first_w,elapsed);
                if (mode==5 && (peak_r<16 || peak_w<16))
                    $fatal(1,"insufficient buffering peak_r=%0d peak_w=%0d",peak_r,peak_w);
            end
        end
    endtask

    initial begin
        // One startup edge plus two coordinated three-edge resets.
        maximum_cycles=7; overlength=0;
        total=0; batch=0; rng=32'h15641fed; read_beats=0; write_beats=0;
        rbursts=0; wbursts=0; concurrent=0; stallout=0; pre_aw=0; bad_resp=0;
        rst=1; idle_inputs();
        for (j=0;j<16384;j=j+1) begin rng=mix(rng); mem[j]=rng; end
        reset_bus();
        clear_plan(); plan_read(0,64,0); plan_write(8192,64,64,0); exercise(0,0);
        clear_plan(); plan_read(1023,67,1); plan_write(9214,69,69,2);
        plan_read(2046,61,2); plan_write(10220,60,60,1);
        plan_read(5,1,0); plan_write(16383,1,1,0); exercise(1,0);
        clear_plan(); plan_read(989,273,3); plan_write(10020,201,201,3); exercise(5,0);
        clear_plan(); plan_read(4040,650,0); plan_write(12000,521,521,0); exercise(3,29);
        clear_plan(); plan_read(3020,2,0); plan_read(4093,3,1);
        plan_read(1000,60,0); plan_write(10420,73,14,0);
        plan_write(9250,185,66,1); plan_write(8195,2,2,0); exercise(3,0);
        clear_plan(); plan_read(220,28,2); plan_write(16360,65,87,3); plan_write(9215,7,14,0); exercise(4,0);
        clear_plan(); plan_read(16367,68,0); plan_read(9215,7,0); exercise(1,0);
        clear_plan(); plan_read(840,4131,2); plan_write(10236,4379,4379,1); exercise(3,0);
        if (!read_beats || !write_beats || !bad_resp || !stallout || overlength<2)
            $fatal(1,"test coverage incomplete");
        $display("DMA batches=%0d cycles=%0d R=%0d W=%0d AR=%0d AW=%0d simultaneous=%0d stalls=%0d leadingW=%0d errors=%0d overlength=%0d budget_bound=%0d watchdog=%0d",
            batch,total,read_beats,write_beats,rbursts,wbursts,concurrent,stallout,pre_aw,bad_resp,overlength,maximum_cycles,WATCHDOG_CYCLES);
        fd=$fopen("result.txt","w");
        if (!fd) $fatal(1,"receipt");
        $fdisplay(fd,"PASS");
        $fclose(fd); $finish;
    end
endmodule
