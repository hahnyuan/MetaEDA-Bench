set_clock_latency -source -early -min -rise  -51.7155 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -52.1595 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -51.7155 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -52.1595 [get_ports {clk}] -clock core 
