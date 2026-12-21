set_clock_latency -source -early -min -rise  -47.4156 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -47.8395 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -47.4156 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -47.8395 [get_ports {clk}] -clock core 
