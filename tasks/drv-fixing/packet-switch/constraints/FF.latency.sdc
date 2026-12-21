set_clock_latency -source -early -min -rise  -56.6217 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -57.4125 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -56.6217 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -57.4125 [get_ports {clk}] -clock core 
