set_clock_latency -source -early -min -rise  -74.4737 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -75.2592 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -74.4737 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -75.2592 [get_ports {clk}] -clock core 
