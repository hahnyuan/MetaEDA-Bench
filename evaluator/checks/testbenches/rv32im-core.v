`timescale 1ns/1ps
module testbench;
    reg clk = 0, resetn = 0, ready = 0;
    reg [31:0] rdata = 0;
    wire req, fetch, halted;
    wire [29:0] word_addr;
    wire [31:0] wdata;
    wire [3:0] wstrb;
    rv32im_core dut (
        .clk(clk), .resetn(resetn), .req(req), .fetch(fetch),
        .word_addr(word_addr), .wdata(wdata), .wstrb(wstrb),
        .ready(ready), .rdata(rdata), .halted(halted)
    );
    always #5 clk = !clk;
    initial begin
        #5000000;
        $fatal(1,"global watchdog");
    end

    localparam [31:0] STOP = 32'h00100073, BASE = 32'h98162000, BANK = 32'h80300000;
    reg [31:0] code [0:2047];
    reg [31:0] model_ram [0:1023], bus_ram [0:1023], regs [0:31];
    reg needed [0:2047], fetched [0:2047];
    reg [29:0] expected_addr [0:1023];
    reg [3:0] expected_lanes [0:1023];
    reg [31:0] expected_word [0:1023], origin [0:1023];
    integer latest [0:1023];
    integer cursor, count, budget, steps, runs, cycles, transfers, stalls, completed;
    reg [31:0] seed, bus_seed;
    function automatic [31:0] advance(input [31:0] v);
        reg [31:0] t;
        begin
            t = v ^ (v << 13);
            t = t ^ (t >> 17);
            advance = t ^ (t << 5);
        end
    endfunction
    function automatic integer index_of(input [31:0] pc);
        case (pc[31:12])
            20'h00000: index_of = pc[11:2];
            20'h80300: index_of = 1024 + pc[11:2];
            default: index_of = -1;
        endcase
    endfunction
    function automatic [31:0] byte_mask(input [3:0] lanes);
        byte_mask = {{8{lanes[3]}},{8{lanes[2]}},{8{lanes[1]}},{8{lanes[0]}}};
    endfunction
    function automatic [31:0] r_type(input [6:0] f7, input [2:0] f3, input [4:0] rd, a, b);
        r_type = {f7,b,a,f3,rd,7'h33};
    endfunction
    function automatic [31:0] i_type(input [6:0] op, input [2:0] f, input [4:0] rd, a, input [11:0] imm);
        i_type = {imm,a,f,rd,op};
    endfunction
    function automatic [31:0] store_op(input [2:0] f, input [4:0] a,b, input [11:0] off);
        store_op = {off[11:5],b,a,f,off[4:0],7'h23};
    endfunction
    function automatic [31:0] branch_op(input [2:0] f, input [4:0] a,b, input [12:0] off);
        branch_op = {off[12],off[10:5],b,a,f,off[4:1],off[11],7'h63};
    endfunction
    function automatic [31:0] jump_op(input [4:0] rd, input [20:0] off);
        jump_op = {off[20],off[10:1],off[11],off[19:12],rd,7'h6f};
    endfunction
    task automatic emit(input [31:0] ins);
        begin
            if (cursor >= 2048) $fatal(1,"program too long");
            code[cursor] = ins;
            cursor = cursor + 1;
        end
    endtask
    task automatic li(input [4:0] rd, input [31:0] value);
        reg [31:0] rounded;
        begin
            rounded = value + 2048;
            emit({rounded[31:12],rd,7'h37});
            emit(i_type(7'h13,0,rd,rd,value[11:0]));
        end
    endtask
    task automatic begin_case;
        integer k;
        begin
            for (k=0; k<2048; k=k+1) begin
                code[k] = 32'hffffffff;
                needed[k] = 0;
                fetched[k] = 0;
            end
            for (k=0; k<1024; k=k+1) begin
                seed = advance(seed);
                model_ram[k] = seed;
                bus_ram[k] = seed;
            end
            bus_seed = seed;
            cursor = 0;
            li(31, BASE + 1024);
        end
    endtask
    task automatic signature(input integer last);
        integer k;
        begin
            for (k=0; k<=last; k=k+1)
                emit(store_op(2,31,k,1024+4*k));
        end
    endtask
    task automatic stop_at(input [31:0] ins);
        begin
            emit(ins);
            emit(store_op(2,31,31,2016));
            emit(jump_op(0,-4));
        end
    endtask

    // Sequential oracle. No dependency on the DUT execution schedule.
    function automatic [31:0] md(input [2:0] f, input [31:0] a,b);
        reg signed [63:0] sa, sb, ua, ub, product;
        begin
            sa = {{32{a[31]}},a};
            sb = {{32{b[31]}},b};
            ua = {32'd0,a};
            ub = {32'd0,b};
            case (f)
                0: md = ua * ub;
                1: begin product = sa * sb; md = product[63:32]; end
                2: begin product = sa * ub; md = product[63:32]; end
                3: begin product = ua * ub; md = product[63:32]; end
                4: if (b == 0) md = '1; else md = sa / sb;
                5: if (b == 0) md = '1; else md = a / b;
                6: if (b == 0) md = a; else md = sa % sb;
                7: if (b == 0) md = a; else md = a % b;
            endcase
        end
    endfunction
    task automatic interpret(input integer delayed);
        integer i, n, slot, sz, lane;
        reg [31:0] pc, next_pc, ins, a,b, v, imm, addr, t, mask;
        reg [4:0] rd;
        reg [2:0] f;
        reg [6:0] op;
        reg stop, write_rd, take;
        begin
            regs[0] = 0;
            for (i=1; i<32; i=i+1) regs[i] = 'x;
            pc = 0;
            budget = 32;
            count = 0;
            steps = 0;
            stop = 0;
            while (!stop) begin
                slot = index_of(pc);
                if (slot < 0 || pc[1:0] || steps >= 3000) $fatal(1,"bad program PC %h",pc);
                needed[slot] = 1;
                ins = code[slot];
                op = ins[6:0];
                rd = ins[11:7];
                f = ins[14:12];
                a = regs[ins[19:15]];
                b = regs[ins[24:20]];
                imm = {{20{ins[31]}},ins[31:20]};
                next_pc = pc + 4;
                steps = steps + 1;
                write_rd = 1;
                v = 'x;
                n = 4;
                case (op)
                    7'h37: v = {ins[31:12],12'b0};
                    7'h17: v = pc + {ins[31:12],12'b0};
                    7'h6f, 7'h67: begin
                        v = pc + 4;
                        n = 8;
                        if (op == 7'h6f)
                            next_pc = pc + {{12{ins[31]}},ins[19:12],ins[20],ins[30:21],1'b0};
                        else next_pc = (a + imm) & 32'hfffffffe;
                    end
                    7'h63: begin
                        write_rd = 0;
                        n = 8;
                        case (f)
                            0: take = a == b;
                            1: take = a != b;
                            4: take = $signed(a) < $signed(b);
                            5: take = $signed(a) >= $signed(b);
                            6: take = a < b;
                            7: take = a >= b;
                            default: $fatal(1,"bad branch");
                        endcase
                        if (take === 1'bx) $fatal(1,"undefined branch operands");
                        if (take) next_pc = pc + {{20{ins[31]}},ins[7],ins[30:25],ins[11:8],1'b0};
                    end
                    7'h33, 7'h13: begin
                        if (op == 7'h33 && ins[31:25] == 1) begin
                            v = md(f,a,b);
                            n = f == 0 ? 27 : 44;
                        end else begin
                            if (op == 7'h13) b = imm;
                            case (f)
                                0: v = op == 7'h33 && ins[30] ? a-b : a+b;
                                1: v = a << b[4:0];
                                2: v = $signed(a) < $signed(b);
                                3: v = a < b;
                                4: v = a ^ b;
                                5: if (ins[30]) v = $signed(a) >>> b[4:0]; else v = a >> b[4:0];
                                6: v = a | b;
                                7: v = a & b;
                            endcase
                        end
                    end
                    7'h03, 7'h23: begin
                        n = 7;
                        write_rd = op == 7'h03;
                        if (!write_rd) imm = {{20{ins[31]}},ins[31:25],ins[11:7]};
                        addr = a + imm;
                        sz = 1 << f[1:0];
                        lane = addr[1:0];
                        if ((^addr) === 1'bx || addr[31:12] != BASE[31:12] || count >= 1024)
                            $fatal(1,"invalid oracle address %h",addr);
                        if (lane % sz) begin
                            stop = 1;
                            write_rd = 0;
                        end else begin
                            origin[count] = pc;
                            expected_addr[count] = addr[31:2];
                            expected_lanes[count] = write_rd ? 0 : ((1 << sz)-1) << lane;
                            mask = byte_mask(expected_lanes[count]);
                            t = model_ram[addr[11:2]];
                            if (write_rd) begin
                                v = t >> (lane*8);
                                case (f)
                                    0: v = {{24{v[7]}},v[7:0]};
                                    1: v = {{16{v[15]}},v[15:0]};
                                    2: v = v;
                                    4: v = {24'b0,v[7:0]};
                                    5: v = {16'b0,v[15:0]};
                                    default: $fatal(1,"bad load");
                                endcase
                                expected_word[count] = t;
                            end else begin
                                if ((^b) === 1'bx) $fatal(1,"undefined store at %h",pc);
                                expected_word[count] = (b << (8*lane)) & mask;
                                model_ram[addr[11:2]] = (t & ~mask) | expected_word[count];
                            end
                            latest[count] = budget + n + (delayed ? 12 : 0);
                            count = count + 1;
                        end
                    end
                    7'h0f: write_rd = 0;
                    default: begin
                        if (ins !== STOP && ins !== 32'h00000073 && ins !== 0 && ins !== 32'hffffffff)
                            $fatal(1,"unknown test opcode %h",ins);
                        write_rd = 0;
                        stop = 1;
                    end
                endcase
                if (write_rd && rd != 0) begin
                    if ((^v) === 1'bx) $fatal(1,"undefined result at %h",pc);
                    regs[rd] = v;
                end
                budget = budget + n + (delayed ? 12 : 0);
                pc = next_pc;
            end
        end
    endtask

    // Drive a response between the falling edge and the next sampling edge.
    // A second snapshot detects requests that change in response to ready/data.
    task automatic run_case(input integer delayed, input integer cancel);
        integer t, idx, k, left, gap, hold_count, term;
        reg valid0, fetch0, halt0, held, done, first_seen;
        reg [29:0] addr0;
        reg [3:0] lanes0;
        reg [31:0] wd0, mask;
        reg [66:0] prior;
        begin
            interpret(delayed);
            runs = runs + 1;
            @(negedge clk);
            resetn = 0;
            ready = 0;
            rdata = '0;
            repeat (4) begin
                @(negedge clk);
                if (req !== 0 || halted !== 0) $fatal(1,"reset did not clear outputs on boot %0d",runs);
            end
            resetn = 1;
            t = 0;
            idx = 0;
            first_seen = 0;
            held = 0;
            done = 0;
            left = 0;
            hold_count = 0;
            term = 0;
            while (!done) begin
                t = t + 1;
                cycles = cycles + 1;
                #1;
                valid0 = req;
                halt0 = halted;
                addr0 = word_addr;
                fetch0 = fetch;
                lanes0 = wstrb;
                wd0 = wdata;
                mask = byte_mask(lanes0);
                if ((^{valid0,halt0}) === 1'bx)
                    $fatal(1,"unknown control boot %0d cycle %0d",runs,t);
                if (held && (!valid0 || {fetch0,addr0,lanes0,wd0 & mask} !== prior))
                    $fatal(1,"request changed under stall boot %0d cycle %0d",runs,t);
                if (valid0) begin
                    if ((^{fetch0,addr0,lanes0,wd0 & mask}) === 1'bx || (fetch0 && |lanes0))
                        $fatal(1,"invalid request boot %0d cycle %0d",runs,t);
                    if (!first_seen && (!fetch0 || addr0 != 0))
                        $fatal(1,"expected boot fetch at zero");
                    first_seen = 1;
                    if (!held) begin
                        left = delayed ? bus_seed[1:0] : 0;
                        if (cancel && !fetch0) left = 3;
                    end
                end
                if (!first_seen && t >= 8) $fatal(1,"late first fetch on boot %0d",runs);
                bus_seed = advance(bus_seed);
                ready = valid0 && left == 0;
                rdata = bus_seed;
                if (valid0 && !fetch0) begin
                    if (idx >= count)
                        $fatal(1,"extra data access at %h boot %0d cycle %0d",{addr0,2'b0},runs,t);
                    if (addr0 !== expected_addr[idx] || lanes0 !== expected_lanes[idx] ||
                        (lanes0 != 0 && (wd0 & mask) !== expected_word[idx]))
                        $fatal(1,"boot %0d cycle %0d op %0d PC %h got %h/%h/%h expected %h/%h/%h",
                            runs,t,idx,origin[idx],{addr0,2'b0},lanes0,wd0 & mask,
                            {expected_addr[idx],2'b0},expected_lanes[idx],expected_word[idx]);
                    if (!fetched[index_of(origin[idx])]) $fatal(1,"data request before instruction fetch");
                    if (ready && !lanes0) begin
                        rdata = bus_ram[addr0[9:0]];
                        if (rdata !== expected_word[idx]) $fatal(1,"oracle/slave memory mismatch");
                    end
                end else if (ready) begin
                    k = index_of({addr0,2'b0});
                    rdata = k < 0 ? 32'hffffffff : code[k];
                end
                #3;
                if ({req,halted} !== {valid0,halt0} ||
                    (valid0 && {fetch,word_addr,wstrb,wdata & mask} !== {fetch0,addr0,lanes0,wd0 & mask}))
                    $fatal(1,"unstable request boot %0d cycle %0d",runs,t);
                held = valid0 && !ready;
                if (held) begin
                    prior = {fetch0,addr0,lanes0,wd0 & mask};
                    left = left - 1;
                    stalls = stalls + 1;
                    if (cancel && !fetch0) begin
                        hold_count = hold_count + 1;
                        if (hold_count == 2) done = 1;
                    end
                end
                if (ready && fetch0 && k >= 0) fetched[k] = 1;
                if (ready && !fetch0) begin
                    if (lanes0 != 0)
                        bus_ram[addr0[9:0]] = (bus_ram[addr0[9:0]] & ~mask) | (wd0 & mask);
                    idx = idx + 1;
                    transfers = transfers + 1;
                end
                if (halt0) begin
                    if (valid0 || idx != count || cancel)
                        $fatal(1,"incorrect halt boot %0d at cycle %0d op %0d/%0d",runs,t,idx,count);
                    term = term + 1;
                    if (term == 9) begin
                        for (k=0; k<2048; k=k+1)
                            if (needed[k] && !fetched[k]) $fatal(1,"missing instruction fetch slot %0d",k);
                        for (k=0; k<1024; k=k+1)
                            if (bus_ram[k] !== model_ram[k]) $fatal(1,"memory differs word %0d",k);
                        completed = completed + steps;
                        done = 1;
                    end
                end else begin
                    if (term != 0) $fatal(1,"halt released without reset");
                    if (idx < count && t >= latest[idx])
                        $fatal(1,"late data transaction boot %0d PC %h deadline %0d",runs,origin[idx],latest[idx]);
                    if (t >= budget) $fatal(1,"late halt boot %0d deadline %0d",runs,budget);
                end
                if (!done) @(negedge clk);
            end
            if (!cancel) $display("boot %0d instructions %0d transactions %0d halt %0d limit %0d",
                                   runs,steps,count,t-8,budget);
        end
    endtask

    // Separate sustained arithmetic, memory and M-extension streams.
    task automatic performance(input integer kind);
        integer i;
        reg [2:0] f;
        begin
            begin_case();
            li(1,seed | 32'h80000001);
            li(2,advance(seed) | 3);
            li(3,32'h7fffffff);
            for (i=0; i<96; i=i+1) begin
                seed = advance(seed);
                case (kind)
                    0: begin
                        f = i % 8;
                        emit(r_type((f==5 || f==0) && i[3] ? 32 : 0,f,1,1,2));
                        emit(i_type(7'h13,4,1,1,seed[11:0]));
                        if ((i%8) == 7) emit(store_op(2,31,1,4*i));
                    end
                    1: begin
                        emit(i_type(3,2,1,31,-4*(i+1)));
                        emit(store_op(2,31,1,4*i));
                    end
                    default: begin
                        f = kind == 2 ? 0 : kind == 3 ? 1+(i%3) : 4+(i%4);
                        emit(r_type(1,f,3,1,2));
                        emit(store_op(2,31,3,4*i));
                        emit(i_type(7'h13,0,1,1,seed[11:0]));
                        emit(i_type(7'h13,4,2,2,seed[23:12]));
                    end
                endcase
            end
            signature(3);
            stop_at(STOP);
            run_case(0,0);
        end
    endtask
    task automatic m_edges;
        integer i,j;
        reg [31:0] a,b;
        begin
            begin_case();
            for (i=0; i<12; i=i+1) begin
                case (i)
                    0: begin a=32'h80000000; b=-1; end
                    1: begin a=32'h80000000; b=0; end
                    2: begin a=32'h7fffffff; b=0; end
                    3: begin a=0; b=0; end
                    4: begin a=32'hffffffff; b=32'hffffffff; end
                    5: begin a=32'h80000000; b=32'h80000000; end
                    6: begin a=-23; b=7; end
                    7: begin a=23; b=-7; end
                    8: begin a=-23; b=-7; end
                    9: begin a=32'hff000103; b=32'h8abcd321; end
                    10: begin a=32'h7fffffff; b=32'h7ffffffe; end
                    default: begin a=32'h80000001; b=3; end
                endcase
                li(1,a);
                li(2,b);
                for (j=0; j<8; j=j+1) emit(r_type(1,j,3+j,1,2));
                signature(10);
                emit(r_type(1,i,0,1,2));
                emit(r_type(1,i,1,1,2));
                emit(r_type(1,7-i,2,1,2));
                signature(2);
            end
            stop_at(32'h00000073);
            run_case(1,0);
        end
    endtask
    task automatic flow;
        integer i,j;
        begin
            begin_case();
            li(1,-1);
            li(2,2);
            li(3,5);
            li(4,0);
            for (i=0; i<8; i=i+1) if (i!=2 && i!=3) begin
                emit(branch_op(i,1,2,8));
                emit(store_op(2,31,2,i*4));
                emit(branch_op(i,2,i<2 ? 2 : 1,8));
                emit(store_op(2,31,1,i*4+32));
            end
            emit(r_type(1,0,4,3,3));
            emit(store_op(2,31,4,128));
            emit(i_type(7'h13,0,3,3,-1));
            emit(branch_op(1,3,0,-12));
            emit(jump_op(5,12));
            emit(i_type(7'h13,0,4,4,-9));
            emit(jump_op(0,12));
            emit(jump_op(6,-8));
            emit(store_op(2,31,0,128));
            li(7,BANK+1);
            emit(i_type(7'h67,0,7,7,0));
            emit(store_op(2,31,0,128));
            signature(10);
            stop_at(STOP);
            cursor = 1024;
            emit({20'h80001,5'd8,7'h17});
            emit({20'hfffff,5'd9,7'h17});
            emit(i_type(7'h67,0,10,7,4));
            emit(store_op(2,31,0,128));
            run_case(1,0);
        end
    endtask
    task automatic memory_edges;
        integer i;
        begin
            begin_case();
            li(1,32'h80ff7f01);
            li(2,32'hfeeda58a);
            emit(store_op(2,31,1,-4));
            for (i=0; i<4; i=i+1) begin
                emit(i_type(3,0,3,31,-4+i));
                emit(i_type(3,4,4,31,-4+i));
                emit(store_op(0,31,2,8+i));
                emit(i_type(3,2,5,31,8));
                signature(5);
            end
            for (i=0; i<4; i=i+2) begin
                emit(i_type(3,1,3,31,-4+i));
                emit(i_type(3,5,4,31,-4+i));
                emit(store_op(1,31,1,8+i));
                emit(i_type(3,2,5,31,8));
                signature(5);
            end
            emit(store_op(2,31,31,32));
            emit(32'h0ff0000f);
            emit(i_type(3,2,0,31,32));
            emit(i_type(3,2,6,31,32));
            emit(i_type(3,2,7,6,-4));
            emit(branch_op(0,7,1,8));
            emit(store_op(2,31,0,128));
            emit(r_type(1,1,8,7,2));
            emit(i_type(7'h13,2,9,1,-2048));
            emit(i_type(7'h13,3,10,1,-1));
            emit(i_type(7'h13,5,11,1,12'h41f));
            emit(i_type(7'h13,1,12,1,31));
            emit(i_type(7'h13,5,13,1,31));
            emit(i_type(7'h13,0,0,0,2047));
            signature(13);
            stop_at(STOP);
            run_case(1,0);
        end
    endtask
    task automatic fault(input integer kind);
        reg [31:0] inst;
        begin
            begin_case();
            li(1,seed);
            emit(store_op(2,31,1,-256));
            case (kind)
                0: inst = 0;
                1: inst = '1;
                2: inst = i_type(3,1,1,31,1);
                3: inst = i_type(3,5,1,31,3);
                4: inst = i_type(3,2,1,31,2);
                5: inst = store_op(1,31,1,1);
                6: inst = store_op(2,31,1,-1);
                default: inst = STOP;
            endcase
            stop_at(inst);
            run_case(1,kind==7);
        end
    endtask
    task automatic mix(input integer length, input integer delayed);
        integer i, a,b,d, off, f;
        begin
            begin_case();
            for (i=1; i<=30; i=i+1) begin
                seed = advance(seed);
                li(i,seed);
            end
            for (i=0; i<length; i=i+1) begin
                seed = advance(seed);
                a = seed[4:0];
                b = seed[9:5];
                d = 1 + (seed[14:10] % 30);
                f = seed[17:15];
                off = seed[27:18] - 512;
                case (seed[31:28])
                    0,1,2,3: emit(r_type(1,f,d,a,b));
                    4,5,6: emit(r_type((f==0 || f==5) && seed[19] ? 32 : 0,f,d,a,b));
                    7,8,9: begin
                        if (f==1 || f==5) off = (off & 31) | ((f==5 && seed[24]) ? 1024 : 0);
                        emit(i_type(7'h13,f,d,a,off));
                    end
                    10,11: begin
                        if (f==3 || f>5) f = 2;
                        emit(i_type(3,f,d,31,off & (-1 << (f&3))));
                    end
                    12,13: begin
                        f = f%3;
                        emit(store_op(f,31,b,off & (-1 << f)));
                    end
                    14: begin
                        emit(branch_op((f==2 || f==3) ? f-2 : f,a,b,8));
                        emit(i_type(7'h13,4,d,a,off));
                    end
                    15: emit({seed[19:0],d[4:0],7'h17});
                endcase
                emit(store_op(2,31,d,512+4*(i%96)));
            end
            signature(31);
            stop_at(STOP);
            run_case(delayed,0);
        end
    endtask
    integer k, fd;
    initial begin
        seed = 32'hd2514fb7;
        runs = 0;
        cycles = 0;
        completed = 0;
        transfers = 0;
        stalls = 0;
        fault(7);
        flow();
        memory_edges();
        m_edges();
        for (k=0; k<7; k=k+1) fault(k);
        for (k=0; k<5; k=k+1) performance(k);
        mix(144,1);
        $display("boots %0d instructions %0d cycles %0d data %0d stalls %0d",
                 runs,completed,cycles,transfers,stalls);
        fd = $fopen("result.txt","w");
        if (!fd) $fatal(1,"cannot create result.txt");
        $fwrite(fd,"PASS");
        $fclose(fd);
        $finish;
    end
endmodule
