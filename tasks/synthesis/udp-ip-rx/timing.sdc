set_units -time ns -capacitance fF
create_clock -name core -period 1.000 [get_ports clk]
set_input_delay -max 0.0 -clock core [get_ports {rst s_ip_hdr_valid s_eth_dest_mac s_eth_src_mac s_eth_type s_ip_version s_ip_ihl s_ip_dscp s_ip_ecn s_ip_length s_ip_identification s_ip_flags s_ip_fragment_offset s_ip_ttl s_ip_protocol s_ip_header_checksum s_ip_source_ip s_ip_dest_ip s_ip_payload_axis_tdata s_ip_payload_axis_tvalid s_ip_payload_axis_tlast s_ip_payload_axis_tuser m_udp_hdr_ready m_udp_payload_axis_tready}]
set_input_delay -min 0.0 -clock core [get_ports {rst s_ip_hdr_valid s_eth_dest_mac s_eth_src_mac s_eth_type s_ip_version s_ip_ihl s_ip_dscp s_ip_ecn s_ip_length s_ip_identification s_ip_flags s_ip_fragment_offset s_ip_ttl s_ip_protocol s_ip_header_checksum s_ip_source_ip s_ip_dest_ip s_ip_payload_axis_tdata s_ip_payload_axis_tvalid s_ip_payload_axis_tlast s_ip_payload_axis_tuser m_udp_hdr_ready m_udp_payload_axis_tready}]
set_output_delay -max 0.0 -clock core [all_outputs]
set_output_delay -min 0.0 -clock core [all_outputs]
set_input_transition 0.01 [get_ports {rst s_ip_hdr_valid s_eth_dest_mac s_eth_src_mac s_eth_type s_ip_version s_ip_ihl s_ip_dscp s_ip_ecn s_ip_length s_ip_identification s_ip_flags s_ip_fragment_offset s_ip_ttl s_ip_protocol s_ip_header_checksum s_ip_source_ip s_ip_dest_ip s_ip_payload_axis_tdata s_ip_payload_axis_tvalid s_ip_payload_axis_tlast s_ip_payload_axis_tuser m_udp_hdr_ready m_udp_payload_axis_tready}]
set_clock_transition 0.01 [get_clocks core]
set_load 1.0 [all_outputs]
