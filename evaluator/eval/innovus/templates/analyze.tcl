source [file join [file dirname [info script]] common.tcl]
set stage analyze
setMultiCpuUsage -localCpu 16
setLibraryUnit -time 1ps -cap 1fF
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
set_propagated_clock [all_clocks]
setAnalysisMode -analysisType onChipVariation -cppr both
setExtractRCMode -engine postRoute -effortLevel medium
extractRC
set_global report_precision 8
timeDesign -postRoute -outDir $out/$stage/setup
timeDesign -postRoute -hold -outDir $out/$stage/hold
checkPlace $out/$stage/placement.rpt
set_global timing_check_timing_report_all_checks true
foreach {view check} {SS setup FF hold} {
    setAnalysisMode -checkType $check
    check_timing -view $view -check_only {uncons_endpoint no_input_delay loop clock_missing_at_sequential_output} -verbose >> $out/$stage/constraints.rpt
}
setAnalysisMode -checkType setup
set_verify_drc_mode -ignore_trial_route false
verify_drc -limit 1000000 -report $out/$stage/drc.rpt
set connectivity_scope {-type all}
source $scripts/connectivity.tcl
set metrics [open $out/$stage/slack_ns.tsv w]
set ns_scale [expr {[get_property [get_designs $top] time_unit_in_second] / 1e-9}]
foreach {check view mode} {setup SS -late hold FF -early} {
    set path [report_timing $mode -view $view -max_paths 1 -collection]
    puts $metrics "$check [expr {[get_property $path slack] * $ns_scale}]"
}
close $metrics
source $scripts/export.tcl
exit
