set_clock_latency -source -early -max -rise  -102.778 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -106.469 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -102.778 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -106.469 [get_ports {clk}] -clock core 
