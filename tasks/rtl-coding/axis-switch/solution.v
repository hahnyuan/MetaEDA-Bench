module axis_switch (
    input  wire         clk,
    input  wire         rst,
    input  wire [127:0] s_axis_tdata,
    input  wire [15:0]  s_axis_tkeep,
    input  wire [3:0]   s_axis_tvalid,
    output wire [3:0]   s_axis_tready,
    input  wire [3:0]   s_axis_tlast,
    input  wire [11:0]  s_axis_tdest,
    input  wire [3:0]   s_axis_tuser,
    output wire [127:0] m_axis_tdata,
    output wire [15:0]  m_axis_tkeep,
    output wire [3:0]   m_axis_tvalid,
    input  wire [3:0]   m_axis_tready,
    output wire [3:0]   m_axis_tlast,
    output wire [3:0]   m_axis_tdest,
    output wire [3:0]   m_axis_tuser
);
endmodule
