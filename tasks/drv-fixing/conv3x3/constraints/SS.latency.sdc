set_clock_latency -source -early -max -rise  -49.9817 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -52.6211 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -49.9817 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -52.6211 [get_ports {clk}] -clock core 
