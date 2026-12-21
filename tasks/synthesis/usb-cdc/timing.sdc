set_units -time ns -capacitance fF
create_clock -name core -period 20.833333333 [get_ports clk]
set_input_delay -max 0.0 -clock core [get_ports {rst_n dp_rx dn_rx out_ready in_data in_valid}]
set_input_delay -min 0.0 -clock core [get_ports {rst_n dp_rx dn_rx out_ready in_data in_valid}]
set_output_delay -max 0.0 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.01 [get_ports {rst_n dp_rx dn_rx out_ready in_data in_valid}]
set_clock_transition 0.01 [get_clocks core]
set_load 1.0 [all_outputs]
