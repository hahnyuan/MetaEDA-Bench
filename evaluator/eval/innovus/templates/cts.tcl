source [file join [file dirname [info script]] common.tcl]
restoreDesign $out/place/place.enc.dat $top
set stage cts
file mkdir $out/$stage
setMultiCpuUsage -localCpu 8
createBasicPathGroups -expanded
setPathGroupOptions reg2out -effortLevel high
setPathGroupOptions in2reg -effortLevel high
set_ccopt_property buffer_cells {BUFx2_ASAP7_75t_R BUFx3_ASAP7_75t_R BUFx5_ASAP7_75t_R}
set_ccopt_property inverter_cells {INVx1_ASAP7_75t_R INVx2_ASAP7_75t_R INVx4_ASAP7_75t_R}
set_ccopt_property target_max_trans 50
create_ccopt_clock_tree_spec
setOptMode -opt_setup_target_slack 0.020 -opt_hold_target_slack 0.010
if {$mode eq "placement"} {
    ccopt_design -outDir $out/$stage/ccopt
} else {
    clock_opt_design -out_dir $out/$stage/ccopt
}
optDesign -postCTS -outDir $out/$stage/opt_setup
optDesign -postCTS -hold -outDir $out/$stage/opt_hold
timeDesign -postCTS -outDir $out/$stage/setup
timeDesign -postCTS -hold -outDir $out/$stage/hold
source $scripts/export.tcl
exit
