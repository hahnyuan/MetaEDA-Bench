module usb_cdc(
    input wire clk,
    input wire rst_n,
    input wire dp_rx, dn_rx,
    output wire dp_pu, tx_en, dp_tx, dn_tx,
    output wire [10:0] frame,
    output wire configured,
    output wire [7:0] out_data,
    output wire out_valid,
    input wire out_ready,
    input wire [7:0] in_data,
    input wire in_valid,
    output wire in_ready
);
endmodule
