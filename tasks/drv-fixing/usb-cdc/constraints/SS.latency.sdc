set_clock_latency -source -early -max -rise  -50.602 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -53.5002 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -50.602 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -53.5002 [get_ports {clk}] -clock core 
