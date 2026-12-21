module rv32im_core (
    input  wire        clk,
    input  wire        resetn,
    output wire        req,
    output wire        fetch,
    output wire [29:0] word_addr,
    output wire [31:0] wdata,
    output wire [3:0]  wstrb,
    input  wire        ready,
    input  wire [31:0] rdata,
    output wire        halted
);
endmodule
