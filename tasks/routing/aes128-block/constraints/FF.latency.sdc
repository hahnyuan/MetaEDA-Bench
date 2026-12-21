set_clock_latency -source -early -min -rise  -52.0244 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -52.561 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -52.0244 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -52.561 [get_ports {clk}] -clock core 
