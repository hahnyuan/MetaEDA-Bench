module cache_controller (
    input  wire        clk,
    input  wire        rst,
    input  wire [5:0]  index,
    input  wire [21:0] tag,
    input  wire        read,
    input  wire        write,
    input  wire        flush,
    output wire        stall,
    output wire        refill,
    output wire        update,
    input  wire        mem_ready,
    output wire        mem_read,
    output wire        mem_write
);
endmodule
