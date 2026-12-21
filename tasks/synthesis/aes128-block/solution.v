module aes128_block (
    input  wire         clk,
    input  wire         rst,
    input  wire         in_valid,
    output wire         in_ready,
    input  wire [127:0] in_key,
    input  wire [127:0] in_block,
    input  wire [7:0]   in_tag,
    output wire         out_valid,
    input  wire         out_ready,
    output wire [127:0] out_block,
    output wire [7:0]   out_tag
);
endmodule
