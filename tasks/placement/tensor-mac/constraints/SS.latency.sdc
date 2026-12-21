set_clock_latency -source -early -max -rise  -112.52 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -114.827 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -112.52 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -114.827 [get_ports {clk}] -clock core 
