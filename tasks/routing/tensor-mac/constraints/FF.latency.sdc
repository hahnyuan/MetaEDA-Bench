set_clock_latency -source -early -min -rise  -60.2327 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -61.3129 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -60.2327 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -61.3129 [get_ports {clk}] -clock core 
