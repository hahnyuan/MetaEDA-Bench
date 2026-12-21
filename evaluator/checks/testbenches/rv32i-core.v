`timescale 1ns/1ps
module testbench;
    reg clk, rst_n, imem_ack, dmem_stall, dmem_ack;
    reg [31:0] imem_data, dmem_rdata;
    wire [29:0] imem_addr;
    wire imem_req, dmem_cyc, dmem_stb, dmem_we;
    wire [31:0] dmem_addr, dmem_wdata;
    wire [3:0] dmem_sel;
    rv32i_core dut (
        .clk(clk),.rst_n(rst_n),.imem_addr(imem_addr),.imem_req(imem_req),
        .imem_ack(imem_ack),.imem_data(imem_data),.dmem_cyc(dmem_cyc),
        .dmem_stb(dmem_stb),.dmem_we(dmem_we),.dmem_addr(dmem_addr),
        .dmem_wdata(dmem_wdata),.dmem_sel(dmem_sel),.dmem_stall(dmem_stall),
        .dmem_ack(dmem_ack),.dmem_rdata(dmem_rdata)
    );
    initial begin clk=0; forever #5 clk=~clk; end
    initial begin #3000000; $fatal(1,"global watchdog"); end

    // Assemble each program in memory. No assembler, DPI or DUT-specific probes.
    reg [31:0] code [0:1023];
    integer size, serial, fd, cycles, nsteps, nevents, totals, totalc, totalops;
    integer imisses, dstalls, delayed;
    reg [31:0] rng;

    function automatic [31:0] advance(input [31:0] state);
        reg [31:0] x;
        begin
            x=state^(state<<13); x=x^(x>>17); advance=x^(x<<5);
        end
    endfunction
    task automatic clear_code;
        integer j;
        begin
            size=0;
            for (j=0;j<1024;j=j+1) code[j]=32'h00000013;
        end
    endtask
    task automatic emit(input [31:0] ins);
        begin
            if(size>1018) $fatal(1,"program too large");
            code[size]=ins; size=size+1;
        end
    endtask
    task automatic it(input [6:0] op,input [4:0] rd,input [2:0] f,
                      input [4:0] rs,input [11:0] k);
        emit({k,rs,f,rd,op});
    endtask
    task automatic li(input [4:0] rd,input [31:0] val);
        reg [31:0] u;
        begin
            u=val+2048;
            emit({u[31:12],rd,7'h37}); it(7'h13,rd,0,rd,val[11:0]);
        end
    endtask
    task automatic opreg(input [4:0] rd,input [2:0] f,input [4:0] a,
                         input [4:0] b,input ext);
        emit({1'b0,ext,5'b0,b,a,f,rd,7'h33});
    endtask
    task automatic store_op(input [2:0] f,input [4:0] a,input [4:0] b,input [11:0] k);
        emit({k[11:5],b,a,f,k[4:0],7'h23});
    endtask
    task automatic branch_op(input [2:0] f,input [4:0] a,input [4:0] b,input [12:0] k);
        emit({k[12],k[10:5],b,a,f,k[4:1],k[11],7'h63});
    endtask
    task automatic jal(input [4:0] rd,input [20:0] k);
        emit({k[20],k[10:1],k[11],k[19:12],rd,7'h6f});
    endtask
    task automatic commit_reg(input [4:0] r);
        store_op(2,0,r,1024+r*4);
    endtask
    task automatic init_regs(input [31:0] seed);
        integer j;
        begin
            rng=seed;
            for(j=1;j<=31;j=j+1) begin rng=advance(rng); li(j,rng); end
        end
    endtask
    task automatic signatures;
        integer j;
        begin
            for(j=0;j<=31;j=j+1) commit_reg(j);
        end
    endtask

    // Independent sequential interpreter. Calculate all golden memory transactions
    // before execution, with their byte enables and pre-write readback words.
    reg [31:0] txaddr [0:2047], txword [0:2047], txpc [0:2047];
    reg [3:0] txsel [0:2047];
    reg txwe [0:2047];
    reg [31:0] ram [0:1023], regs [0:31];

    function automatic [31:0] bitmask(input [3:0] sel);
        bitmask={{8{sel[3]}},{8{sel[2]}},{8{sel[1]}},{8{sel[0]}}};
    endfunction
    // High-address code used in the indirect jump stress test is banked.
    function automatic [31:0] read_inst(input [31:0] pc);
        if(pc[31:12]==0) read_inst=code[pc[11:2]];
        else if(pc[31:12]==20'h92345)
            case(pc[11:0])
                0: read_inst=32'h00000797; // AUIPC x15,0
                4: read_inst=32'h00070067; // JALR x0,0(x14)
                default: read_inst=32'h00002023; // poison wrong path
            endcase
        else read_inst=32'h00002023;
    endfunction

    task automatic interpret(input [31:0] seed);
        reg [31:0] pc,npc,ins,a,b,y,k,w,adr,sdata,mask,wordval;
        reg [6:0] opc;
        reg [4:0] rd;
        reg [2:0] f;
        reg wr,take;
        reg [3:0] sel;
        integer j;
        begin
            pc=0; nevents=0; nsteps=0;
            for(j=0;j<1024;j=j+1) ram[j]=advance(seed+j*32'h9e3779b9);
            for(j=1;j<=31;j=j+1) regs[j]=32'hxxxxxxxx;
            regs[0]=0;
            while(pc!=size*4) begin
                if(nsteps>3000 || nevents>2046 || pc[1:0]!==0 || ^pc===1'bx)
                    $fatal(1,"interpreter PC/state invalid: %h",pc);
                nsteps=nsteps+1;
                ins=read_inst(pc); opc=ins[6:0]; rd=ins[11:7]; f=ins[14:12];
                a=regs[ins[19:15]]; b=regs[ins[24:20]];
                k={{20{ins[31]}},ins[31:20]};
                npc=pc+4; wr=1; y=0; take=0;
                case(opc)
                    7'h37: y={ins[31:12],12'd0};
                    7'h17: y=pc+{ins[31:12],12'd0};
                    7'h33,7'h13: begin
                        if(opc==7'h13) b=k;
                        case(f)
                            0: y=(opc==7'h33 && ins[30]) ? a-b : a+b;
                            1: y=a<<b[4:0];
                            2: y=$signed(a)<$signed(b);
                            3: y=a<b;
                            4: y=a^b;
                            5: if(ins[30]) y=$signed(a)>>>b[4:0]; else y=a>>b[4:0];
                            6: y=a|b;
                            7: y=a&b;
                        endcase
                    end
                    7'h03,7'h23: begin
                        wr=(opc==7'h03);
                        if(!wr) k={{20{ins[31]}},ins[31:25],ins[11:7]};
                        adr=a+k; w=ram[adr[11:2]];
                        if(^adr===1'bx || (f[1:0]==1 && adr[0]) || (f[1:0]==2 && adr[1:0]!=0))
                            $fatal(1,"bad generated address %h at %h",adr,pc);
                        wordval=w>>(8*adr[1:0]);
                        case(f[1:0])
                            0:begin
                                sel=1<<adr[1:0];
                                y={{24{!f[2]&&wordval[7]}},wordval[7:0]};
                            end
                            1:begin
                                sel=3<<adr[1:0];
                                y={{16{!f[2]&&wordval[15]}},wordval[15:0]};
                            end
                            2:begin sel=15; y=w; end
                            default:$fatal(1,"bad generated access width");
                        endcase
                        sdata=b<<(8*adr[1:0]); mask=bitmask(sel);
                        txwe[nevents]=!wr; txsel[nevents]=sel; txpc[nevents]=pc;
                        txaddr[nevents]=adr; txword[nevents]=wr ? w : (sdata&mask);
                        if(^txword[nevents]===1'bx) $fatal(1,"undefined golden transaction");
                        nevents=nevents+1;
                        if(!wr) ram[adr[11:2]]=(w&~mask)|(sdata&mask);
                    end
                    7'h63: begin
                        wr=0;
                        case(f)
                            0:take=a==b;
                            1:take=a!=b;
                            4:take=$signed(a)<$signed(b);
                            5:take=$signed(a)>=$signed(b);
                            6:take=a<b;
                            7:take=a>=b;
                            default:$fatal(1,"illegal branch");
                        endcase
                        if(^take===1'bx) $fatal(1,"undefined branch");
                        if(take) npc=pc+{{19{ins[31]}},ins[31],ins[7],ins[30:25],ins[11:8],1'b0};
                    end
                    7'h6f:begin
                        y=pc+4; npc=pc+{{11{ins[31]}},ins[31],ins[19:12],ins[20],ins[30:21],1'b0};
                    end
                    7'h67:begin y=pc+4; npc=(a+k)&32'hfffffffe; end
                    7'h0f:wr=0;
                    default:$fatal(1,"illegal test instruction: %h",ins);
                endcase
                if(wr && rd!=0) begin
                    if(^y===1'bx) $fatal(1,"read uninitialized register at %h",pc);
                    regs[rd]=y;
                end
                pc=npc;
            end
            if(nevents==0) $fatal(1,"no architectural signature generated");
            // Final instruction is a self jump. Any adjacent wrong-path memory
            // traffic invalidates the submission, including after last store.
            code[size]=32'h0000006f;
            code[size+1]=32'h00002023;
            code[size+2]=32'h00002023;
        end
    endtask
    task automatic execute(input [31:0] seed, input noisy, input integer limit_first,
                           input abort_at_request);
        integer n, pending, drain, held, gaps, limit, started;
        reg [31:0] ri,rd;
        reg [29:0] qa;
        reg qi;
        reg [70:0] qd;
        begin
            serial=serial+1;
            interpret(seed);
            @(negedge clk);
            rst_n=0; imem_ack=0; dmem_ack=0; dmem_stall=0; dmem_rdata=0; imem_data=0;
            #2;
            if({imem_req,dmem_cyc,dmem_stb}!==3'b000) $fatal(1,"asynchronous reset failed");
            repeat(3) @(posedge clk);
            n=0; pending=0; drain=0; held=0; gaps=0; started=0;
            ri=seed; rd=seed^32'hbc922711; cycles=0;
            limit=24*nsteps+48;
            while(drain<16 && !(abort_at_request && pending!=0)) begin
                @(negedge clk);
                rst_n=1;
                #1;
                cycles=cycles+1;
                if(cycles>limit || (n==0 && limit_first>0 && cycles>limit_first))
                    $fatal(1,"timeout/throughput test=%0d cycles=%0d events=%0d/%0d",serial,cycles,n,nevents);
                ri=advance(ri); rd=advance(rd);
                qd={dmem_cyc,dmem_stb,dmem_we,dmem_addr,dmem_sel,dmem_wdata};
                dmem_ack=(pending==1);
                dmem_rdata=dmem_ack ? txword[n-1] : ~rd;
                dmem_stall=dmem_stb && noisy && (rd[2:0]<3) && held<3;
                #1;
                qa=imem_addr; qi=imem_req;
                if(^{imem_req,dmem_cyc,dmem_stb}===1'bx)
                    $fatal(1,"unknown request control test=%0d cycle=%0d",serial,cycles);
                if(imem_req && ^imem_addr===1'bx) $fatal(1,"invalid fetch address");
                if(imem_req && !started) begin
                    if(imem_addr!==0) $fatal(1,"wrong restart PC");
                    started=1;
                end
                imem_ack=imem_req && (!noisy || ri[2:0]>1 || gaps==3);
                if(imem_req && !imem_ack) begin gaps=gaps+1; imisses=imisses+1; end
                else gaps=0;
                imem_data=imem_ack ? read_inst({imem_addr,2'b00}) : 32'h00002023;
                @(posedge clk);
                if(imem_req!==qi || (qi && imem_addr!==qa))
                    $fatal(1,"unstable instruction request");
                if(dmem_stb!==qd[69] || (dmem_stb && qd!=={dmem_cyc,dmem_stb,dmem_we,dmem_addr,dmem_sel,dmem_wdata}))
                    $fatal(1,"data request changed with response");
                if(!started && cycles>=10) $fatal(1,"missing fetch test=%0d cycle=%0d",serial,cycles);
                if(pending!=0) begin
                    if(!dmem_cyc || dmem_stb) $fatal(1,"aborted or overlapping request");
                    pending=pending-1;
                end else if(dmem_stb) begin
                    if(!dmem_cyc || n>=nevents) $fatal(1,"unexpected data transfer");
                    if(dmem_addr!==txaddr[n] || dmem_sel!==txsel[n] || dmem_we!==txwe[n] ||
                       (txwe[n] && (dmem_wdata&bitmask(txsel[n]))!==txword[n]))
                        $fatal(1,"test=%0d txn=%0d pc=%h expected we/addr/sel/data %b/%h/%h/%h got %b/%h/%h/%h",
                               serial,n,txpc[n],txwe[n],txaddr[n],txsel[n],txword[n],
                               dmem_we,dmem_addr,dmem_sel,dmem_wdata);
                    if(dmem_stall) begin
                        held=held+1; dstalls=dstalls+1;
                    end else begin
                        pending=noisy ? (1+rd[6:5]) : 1;
                        if(pending>1) delayed=delayed+1;
                        n=n+1; held=0;
                    end
                end else if(held!=0) $fatal(1,"dropped request under stall");
                if(n==nevents && pending==0) drain=drain+1;
            end
            $display("rv32 case=%0d seed=%h waits=%b abort=%b cycles=%0d instructions=%0d transfers=%0d",
                serial,seed,noisy,abort_at_request,cycles,nsteps,n);
            totalc=totalc+cycles; totals=totals+n;
            if(!abort_at_request) totalops=totalops+nsteps;
        end
    endtask

    task automatic throughput(input [31:0] seed);
        integer j;
        begin
            clear_code();
            li(1,seed); rng=seed;
            for(j=0;j<192;j=j+1) begin
                rng=advance(rng);
                case(j%5)
                    0:it(7'h13,1,4,1,rng[11:0]);
                    1:it(7'h13,1,0,1,rng[11:0]);
                    2:opreg(1,0,1,1,0);
                    3:it(7'h13,1,6,1,rng[11:0]);
                    4:it(7'h13,1,5,1,12'h401);
                endcase
            end
            commit_reg(1);
            execute(seed,0,204,0);
        end
    endtask

    task automatic arithmetic;
        integer j;
        begin
            clear_code(); init_regs(32'h56789abc);
            li(3,32'h80000001); li(4,32'h7fffffff); li(5,32'hffffffff);
            // x0 writes, wraparound, sign extension and shift counts 0 and 31.
            it(7'h13,0,0,0,1); it(7'h13,6,0,0,-1); commit_reg(0); commit_reg(6);
            opreg(6,0,4,5,1); commit_reg(6);
            opreg(6,0,4,3,0); commit_reg(6);
            opreg(6,0,3,4,1); commit_reg(6);
            opreg(6,5,3,5,1); commit_reg(6);
            it(7'h13,6,5,3,12'h41f); commit_reg(6);
            for(j=0;j<8;j=j+1) begin
                opreg(7,j,3,5,0); commit_reg(7);
                opreg(7,j,4,3,0); commit_reg(7);
                it(7'h13,7,j,3,(j==1 || j==5) ? 31 : 12'h800); commit_reg(7);
                it(7'h13,7,j,4,(j==1 || j==5) ? 0 : 12'h7ff); commit_reg(7);
            end
            signatures(); execute(32'h1b13209d,0,0,0);
        end
    endtask

    task automatic memory(input noisy,input abort_at_request);
        integer j;
        begin
            clear_code();
            li(1,32'hc912340c); li(2,32'h80ff07a5); li(3,32'h12eeff81);
            store_op(2,1,2,-12); emit(32'h0ff0000f); // FENCE
            it(7'h03,4,2,1,-12); opreg(4,4,4,3,0); commit_reg(4);
            it(7'h03,0,2,1,-12); it(7'h13,6,0,0,1); commit_reg(6);
            for(j=0;j<4;j=j+1) begin
                it(7'h03,5,0,1,j-12); commit_reg(5);
                it(7'h03,5,4,1,j-12); commit_reg(5);
                store_op(0,1,3,j-12); it(7'h03,7,2,1,-12); commit_reg(7);
            end
            for(j=0;j<4;j=j+2) begin
                it(7'h03,5,1,1,j-12); commit_reg(5);
                it(7'h03,5,5,1,j-12); commit_reg(5);
                store_op(1,1,2,j-12); it(7'h03,7,2,1,-12); commit_reg(7);
            end
            // Load-to-address, load-to-branch and forwarding to both inputs.
            store_op(2,1,1,0); it(7'h03,9,2,1,0); it(7'h03,10,2,9,-12);
            opreg(11,0,10,10,0); commit_reg(11);
            it(7'h03,12,2,1,0); branch_op(0,12,1,8); store_op(2,0,0,0);
            commit_reg(12); execute(32'h7cb7698d,noisy,0,abort_at_request);
        end
    endtask

    task automatic control(input noisy);
        integer j,p;
        begin
            clear_code(); init_regs(32'h9a4b7c01);
            li(1,-1); li(2,1); li(3,0);
            for(j=0;j<8;j=j+1) if(j!=2 && j!=3) begin
                // Both outcomes of all legal branch types, including boundary signs.
                branch_op(j,1,(j<=1)?1:2,12); store_op(2,0,2,44); it(7'h13,3,0,3,3);
                branch_op(j,2,1,12); store_op(2,0,1,56); it(7'h13,3,0,3,5);
            end
            it(7'h13,4,0,0,7); it(7'h13,4,0,4,-1);
            branch_op(1,4,0,-4); commit_reg(4);
            jal(5,12); store_op(2,0,0,0); store_op(2,0,0,4);
            commit_reg(5); emit({20'hfeaaa,5'd6,7'h17}); commit_reg(6);
            // JAL into a block, backwards JAL, then jump past a poison slot.
            jal(0,12); jal(7,16); store_op(2,0,0,0); jal(8,-8); store_op(2,0,0,0);
            commit_reg(7); commit_reg(8);
            p=size*4;
            li(9,p+21); it(7'h67,9,0,9,0); store_op(2,0,0,12); store_op(2,0,0,16);
            emit({20'd0,5'd10,7'h17}); commit_reg(9); commit_reg(10);
            li(13,32'h92345005); it(7'h67,14,0,13,-4);
            commit_reg(15); commit_reg(14); signatures(); execute(32'h1ffba886,noisy,0,0);
        end
    endtask
    task automatic random_program(input [31:0] seed, input noisy);
        integer j,off;
        reg [4:0] r,a,b;
        reg [2:0] f;
        begin
            clear_code(); init_regs(seed);
            for(j=0;j<180;j=j+1) begin
                rng=advance(rng); r=1+(rng[4:0]%31); a=rng[9:5]; b=rng[14:10];
                f=rng[17:15]; off=rng[31:24]*4;
                case(rng[21:18])
                    0,1,2,3,4:opreg(r,f,a,b,rng[23] && (f==0 || f==5));
                    5,6,7,8:it(7'h13,r,f,a,(f==1 || f==5)? {1'b0,(f==5 && rng[23]),5'b0,b}:rng[31:20]);
                    9:store_op(2,0,b,off);
                    10:begin it(7'h03,r,2,0,off); opreg(r,0,r,a,0); end
                    11:begin branch_op((f==2 || f==3) ? 1 : f,a,b,8); store_op(2,0,r,off); end
                    12:emit({rng[31:12],r,7'h17});
                    13:li(r,rng);
                    14:begin store_op(0,0,b,off+rng[23:22]); it(7'h03,r,0,0,off+rng[23:22]); end
                    15:begin store_op(1,0,a,off+2); it(7'h03,r,5,0,off+2); end
                endcase
                if(j%8==0) commit_reg(r);
            end
            signatures(); execute(seed,noisy,0,0);
        end
    endtask
    initial begin
        rst_n=1; imem_ack=0; dmem_stall=0; dmem_ack=0; imem_data=0; dmem_rdata=0;
        serial=0; totals=0; totalc=0; totalops=0; imisses=0; dstalls=0; delayed=0;
        throughput(32'h8ad14b77); arithmetic();
        memory(0,0); control(0);
        memory(1,1); // Asynchronously cancel the transaction by rebooting.
        memory(1,0); control(1); random_program(32'h54fc028d,0); random_program(32'hd3867179,1);
        if(imisses<30 || dstalls<15 || delayed<15) $fatal(1,"insufficient backpressure");
        $display("RV32I cases=%0d cycles=%0d instructions=%0d events=%0d ifetch_wait=%0d stall=%0d ack_wait=%0d",
            serial,totalc,totalops,totals,imisses,dstalls,delayed);
        fd=$fopen("result.txt","w");
        if(fd==0) $fatal(1,"cannot write result");
        $fdisplay(fd,"PASS"); $fclose(fd); $finish;
    end
endmodule
