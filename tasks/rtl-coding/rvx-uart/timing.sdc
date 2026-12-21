set_units -time ns -capacitance fF
create_clock -name core -period 1.000 [get_ports clk]
set_input_delay -max 0.0 -clock core [get_ports {reset_n rw_address read_request write_data write_strobe write_request uart_rx}]
set_input_delay -min 0.0 -clock core [get_ports {reset_n rw_address read_request write_data write_strobe write_request uart_rx}]
set_output_delay -max 0.0 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.01 [get_ports {reset_n rw_address read_request write_data write_strobe write_request uart_rx}]
set_clock_transition 0.01 [get_clocks core]
set_load 1.0 [all_outputs]
