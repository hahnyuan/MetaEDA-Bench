set_clock_latency -source -early -max -rise  -103.396 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -106.379 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -103.396 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -106.379 [get_ports {clk}] -clock core 
