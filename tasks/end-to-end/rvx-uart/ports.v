module rvx_uart (
    input wire clk,
    input wire reset_n,
    input  wire [ 4:0] rw_address,
    output wire [31:0] read_data,
    input  wire        read_request,
    output wire read_response,
    input  wire [31:0] write_data,
    input  wire [ 3:0] write_strobe,
    input  wire        write_request,
    output wire write_response,
    input  wire uart_rx,
    output wire uart_tx,
    output wire uart_irq
);
endmodule
