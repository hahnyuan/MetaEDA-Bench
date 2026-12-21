set_clock_latency -source -early -min -rise  -52.9649 [get_ports {clk}] -clock core 
set_clock_latency -source -early -min -fall  -53.5748 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -rise  -52.9649 [get_ports {clk}] -clock core 
set_clock_latency -source -late -min -fall  -53.5748 [get_ports {clk}] -clock core 
