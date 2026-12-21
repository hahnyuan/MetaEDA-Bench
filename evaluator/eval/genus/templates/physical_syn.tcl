source [file join [file dirname [info script]] common.tcl]
file mkdir $out/syn
read_mmmc $scripts/mmmc.tcl
read_physical -lefs $lefs
if {$input_kind eq "netlist"} {
    read_netlist $netlist -top $top
    current_design $top
    init_design
} else {
    read_hdl -sv $netlist
    elaborate $top
    init_design
    set_db [current_design] .retime true
    set_db syn_generic_effort high
    set_db syn_map_effort high
    set_db syn_opt_effort high
    syn_generic
    syn_map
    syn_opt
}
create_floorplan -site $site -core_density_size [list 1.0 $density 1.08 1.08 1.08 1.08]
write_hdl -mapped > $out/syn/syn.v
write_sdc -view SS > $out/syn/syn.sdc
write_def > $out/syn/syn.def
write_db $out/syn/syn.db
write_mmmc -dir $out/syn/mmmc
report_qor > $out/syn/qor.rpt
report_area > $out/syn/area.rpt
set done [open $out/syn/complete w]
puts $done complete
close $done
exit
