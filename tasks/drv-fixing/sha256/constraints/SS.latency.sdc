set_clock_latency -source -early -max -rise  -95.437 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -98.6158 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -95.437 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -98.6158 [get_ports {clk}] -clock core 
