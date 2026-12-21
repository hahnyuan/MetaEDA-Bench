set_clock_latency -source -early -max -rise  -103.48 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -106.949 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -103.48 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -106.949 [get_ports {clk}] -clock core 
