set_units -time ns -capacitance fF
create_clock -name core -period 1.500 [get_ports clk]
set_input_delay -max 0.0 -clock core [get_ports {rst s_axil_awaddr s_axil_awprot s_axil_awvalid s_axil_wdata s_axil_wstrb s_axil_wvalid s_axil_bready s_axil_araddr s_axil_arprot s_axil_arvalid s_axil_rready m_axil_awready m_axil_wready m_axil_bresp m_axil_bvalid m_axil_arready m_axil_rdata m_axil_rresp m_axil_rvalid}]
set_input_delay -min 0.0 -clock core [get_ports {rst s_axil_awaddr s_axil_awprot s_axil_awvalid s_axil_wdata s_axil_wstrb s_axil_wvalid s_axil_bready s_axil_araddr s_axil_arprot s_axil_arvalid s_axil_rready m_axil_awready m_axil_wready m_axil_bresp m_axil_bvalid m_axil_arready m_axil_rdata m_axil_rresp m_axil_rvalid}]
set_output_delay -max 0.0 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.01 [get_ports {rst s_axil_awaddr s_axil_awprot s_axil_awvalid s_axil_wdata s_axil_wstrb s_axil_wvalid s_axil_bready s_axil_araddr s_axil_arprot s_axil_arvalid s_axil_rready m_axil_awready m_axil_wready m_axil_bresp m_axil_bvalid m_axil_arready m_axil_rdata m_axil_rresp m_axil_rvalid}]
set_clock_transition 0.01 [get_clocks core]
set_load 1.0 [all_outputs]
