set_clock_latency -source -early -min -rise  -23.1119 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -23.4494 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -23.1119 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -23.4494 [get_ports {clk}] -clock core 
