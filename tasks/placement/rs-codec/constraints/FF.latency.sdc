set_clock_latency -source -early -min -rise  -32.9784 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -33.8017 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -32.9784 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -33.8017 [get_ports {clk}] -clock core 
