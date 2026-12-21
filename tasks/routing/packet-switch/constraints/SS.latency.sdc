set_clock_latency -source -early -max -rise  -108.536 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -112.025 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -108.536 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -112.025 [get_ports {clk}] -clock core 
