set_clock_latency -source -early -max -rise  -55.9673 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -58.9269 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -55.9673 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -58.9269 [get_ports {clk}] -clock core 
