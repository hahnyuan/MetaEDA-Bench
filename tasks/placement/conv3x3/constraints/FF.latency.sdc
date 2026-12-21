set_clock_latency -source -early -min -rise  -27.5966 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -27.9663 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -27.5966 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -27.9663 [get_ports {clk}] -clock core 
