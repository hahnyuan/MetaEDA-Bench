set_units -time ns -capacitance fF
create_clock -name core -period 1.000 [get_ports clk]
set_input_delay -max 0.0 -clock core [get_ports {rst s_axis_cmd_address s_axis_cmd_start s_axis_cmd_read s_axis_cmd_write s_axis_cmd_write_multiple s_axis_cmd_stop s_axis_cmd_valid s_axis_data_tdata s_axis_data_tvalid s_axis_data_tlast m_axis_data_tready scl_i sda_i prescale stop_on_idle}]
set_input_delay -min 0.0 -clock core [get_ports {rst s_axis_cmd_address s_axis_cmd_start s_axis_cmd_read s_axis_cmd_write s_axis_cmd_write_multiple s_axis_cmd_stop s_axis_cmd_valid s_axis_data_tdata s_axis_data_tvalid s_axis_data_tlast m_axis_data_tready scl_i sda_i prescale stop_on_idle}]
set_output_delay -max 0.0 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.01 [get_ports {rst s_axis_cmd_address s_axis_cmd_start s_axis_cmd_read s_axis_cmd_write s_axis_cmd_write_multiple s_axis_cmd_stop s_axis_cmd_valid s_axis_data_tdata s_axis_data_tvalid s_axis_data_tlast m_axis_data_tready scl_i sda_i prescale stop_on_idle}]
set_clock_transition 0.01 [get_clocks core]
set_load 1.0 [all_outputs]
