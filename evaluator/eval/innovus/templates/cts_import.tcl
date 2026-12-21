setMultiCpuUsage -localCpu 16
# Original task SDC is in ns; do not import another tree's CTS latency.
setLibraryUnit -time 1ns -cap 1fF
set init_verilog $out/extract/design.v
set init_top_cell $top
set init_lef_file $lefs
set init_pwr_net VDD
set init_gnd_net VSS
set init_mmmc_version 2
set init_mmmc_file $constraints
init_design
update_rc_corner -name RC -qrc_tech $qrc
setDesignMode -process 7 -bottomRoutingLayer 2 -topRoutingLayer 7
defIn $candidate
globalNetConnect VDD -type pgpin -pin VDD -inst *
globalNetConnect VSS -type pgpin -pin VSS -inst *
globalNetConnect VDD -type tiehi -inst *
globalNetConnect VSS -type tielo -inst *
set_interactive_constraint_modes [all_constraint_modes -active]
