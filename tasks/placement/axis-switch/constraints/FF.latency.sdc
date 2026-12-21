set_clock_latency -source -early -min -rise  -27.9465 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -28.3967 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -27.9465 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -28.3967 [get_ports {clk}] -clock core 
