set_units -time ns -capacitance fF
create_clock -name core -period 1.500 [get_ports clk]
set_input_delay -max 0.0 -clock core [get_ports {rst_n imem_ack imem_data dmem_stall dmem_ack dmem_rdata}]
set_input_delay -min 0.0 -clock core [get_ports {rst_n imem_ack imem_data dmem_stall dmem_ack dmem_rdata}]
set_output_delay -max 0.0 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.01 [get_ports {rst_n imem_ack imem_data dmem_stall dmem_ack dmem_rdata}]
set_clock_transition 0.01 [get_clocks core]
set_load 1.0 [all_outputs]
