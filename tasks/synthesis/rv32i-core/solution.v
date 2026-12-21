module rv32i_core (
    input  wire        clk,
    input  wire        rst_n,
    output wire [29:0] imem_addr,
    output wire        imem_req,
    input  wire        imem_ack,
    input  wire [31:0] imem_data,
    output wire        dmem_cyc,
    output wire        dmem_stb,
    output wire        dmem_we,
    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    output wire [3:0]  dmem_sel,
    input  wire        dmem_stall,
    input  wire        dmem_ack,
    input  wire [31:0] dmem_rdata
);
endmodule
