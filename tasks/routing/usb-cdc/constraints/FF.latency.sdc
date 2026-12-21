set_clock_latency -source -early -min -rise  -28.1419 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -28.626 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -28.1419 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -28.626 [get_ports {clk}] -clock core 
