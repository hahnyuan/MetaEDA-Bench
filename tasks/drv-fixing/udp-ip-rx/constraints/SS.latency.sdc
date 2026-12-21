set_clock_latency -source -early -max -rise  -46.6606 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -49.6051 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -46.6606 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -49.6051 [get_ports {clk}] -clock core 
