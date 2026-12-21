set_clock_latency -source -early -min -rise  -24.7083 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -25.0335 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -24.7083 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -25.0335 [get_ports {clk}] -clock core 
