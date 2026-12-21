module tensor_mac (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         in_valid,
    output wire         in_ready,
    input  wire         in_clear,
    input  wire         in_last,
    input  wire [47:0]  in_a,
    input  wire [47:0]  in_b,
    output wire         out_valid,
    input  wire         out_ready,
    output wire [447:0] out_c
);
endmodule
