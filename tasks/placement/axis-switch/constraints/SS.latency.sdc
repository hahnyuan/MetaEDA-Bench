set_clock_latency -source -early -max -rise  -50.1959 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -53.1704 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -50.1959 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -53.1704 [get_ports {clk}] -clock core 
