module rs_codec (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       in_valid,
    output wire       in_ready,
    input  wire       in_decode,
    input  wire [7:0] in_data,
    output wire       out_valid,
    input  wire       out_ready,
    output wire [7:0] out_data,
    output wire       out_last,
    output wire [2:0] out_errors,
    output wire       out_fail
);

endmodule
