set_clock_latency -source -early -min -rise  -48.5342 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -49.0306 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -48.5342 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -49.0306 [get_ports {clk}] -clock core 
