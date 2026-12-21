set_clock_latency -source -early -max -rise  -44.4268 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -47.581 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -44.4268 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -47.581 [get_ports {clk}] -clock core 
