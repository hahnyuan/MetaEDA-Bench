module sha256 (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         start,
    input  wire [511:0] data_in,
    output wire [255:0] hash_out,
    output wire         valid
);
endmodule
