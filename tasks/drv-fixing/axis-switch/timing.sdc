set_units -time ns -capacitance fF
create_clock -name core -period 1.000 [get_ports clk]
set_input_delay -max 0.0 -clock core [get_ports {rst s_axis_tdata s_axis_tkeep s_axis_tvalid s_axis_tlast s_axis_tdest s_axis_tuser m_axis_tready}]
set_input_delay -min 0.0 -clock core [get_ports {rst s_axis_tdata s_axis_tkeep s_axis_tvalid s_axis_tlast s_axis_tdest s_axis_tuser m_axis_tready}]
set_output_delay -max 0.0 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.01 [get_ports {rst s_axis_tdata s_axis_tkeep s_axis_tvalid s_axis_tlast s_axis_tdest s_axis_tuser m_axis_tready}]
set_clock_transition 0.01 [get_clocks core]
set_load 1.0 [all_outputs]
