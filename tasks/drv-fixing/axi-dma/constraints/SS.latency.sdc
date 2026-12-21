set_clock_latency -source -early -max -rise  -149.422 [get_ports {clk}] -clock core 
set_clock_latency -source -early -max -fall  -153.629 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -rise  -149.422 [get_ports {clk}] -clock core 
set_clock_latency -source -late -max -fall  -153.629 [get_ports {clk}] -clock core 
