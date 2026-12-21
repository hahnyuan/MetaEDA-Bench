source [file join [file dirname [info script]] common.tcl]
set stage route
file mkdir $out/$stage
setMultiCpuUsage -localCpu 16
# Restart after extraction to avoid the observed 23.14 RCDB thread failure.
if {$env(ROUTE_PASS) eq "route"} {
    file delete -force $out/acceptance.json
    restoreDesign $out/cts/cts.enc.dat $top
    setNanoRouteMode -routeBottomRoutingLayer 2 -routeTopRoutingLayer 7 -routeWithTimingDriven true -routeWithSiDriven true
    routeDesign
    setAnalysisMode -analysisType onChipVariation -cppr both
    setExtractRCMode -engine postRoute -effortLevel medium
    extractRC
    saveDesign $out/$stage/routed.enc
    exit
}
restoreDesign $out/$stage/routed.enc.dat $top
createBasicPathGroups -expanded
setPathGroupOptions reg2out -effortLevel high
setPathGroupOptions in2reg -effortLevel high
# Round-trip SPEF avoids the 23.14 RCDB reader thread assertion.
extractRC
rcOut -rc_corner RC -spef $out/$stage/preopt.spef
spefIn -rc_corner RC $out/$stage/preopt.spef
setOptMode -opt_setup_target_slack 0.020
optDesign -postRoute -outDir $out/$stage/opt_setup
extractRC
rcOut -rc_corner RC -spef $out/$stage/setup.spef
spefIn -rc_corner RC $out/$stage/setup.spef
setOptMode -opt_hold_target_slack 0.010
optDesign -postRoute -hold -outDir $out/$stage/opt_hold
addFiller -cell {FILLERxp5_ASAP7_75t_R} -prefix FILL
sroute -connect corePin -nets {VDD VSS} -layerChangeRange {M1 M1} -allowLayerChange 0
setViaGenMode -ignore_viarule_enclosure true
editPowerVia -bottom_layer M1 -top_layer M2 -add_vias 1 -orthogonal_only 0
setViaGenMode -ignore_viarule_enclosure false
editTrim -nets {VDD VSS} -layers {M2 M3 M4 M5 M6 M7 M8}
routeDesign -viaOpt
set_verify_drc_mode -ignore_trial_route false
verify_drc -limit 1000000 -report $out/$stage/pre_repair_drc.rpt
# Select every net with a reported via enclosure violation, on any layer.
set report [open $out/$stage/pre_repair_drc.rpt r]
set repair_nets {}
foreach {match net} [regexp -all -inline {VIAENCLOSURE:[^\n]*Net (\S+)} [read $report]] {
    lappend repair_nets $net
}
close $report
set repair_nets [lsort -unique $repair_nets]
if {[llength $repair_nets]} {
    deselectAll
    foreach net $repair_nets {
        editDelete -nets $net -type Regular
        setAttribute -net $net -bottom_preferred_routing_layer 2 -top_preferred_routing_layer 5 -preferred_routing_layer_effort hard
        selectNet $net
    }
    setNanoRouteMode -route_selected_net_only true
    routeDesign
    setNanoRouteMode -route_selected_net_only false
}
verify_drc -limit 1000000 -report $out/$stage/before_eco.rpt
ecoRoute -fix_drc
extractRC
rcOut -rc_corner RC -spef $out/$stage/route.spef
spefIn -rc_corner RC $out/$stage/route.spef
set_global report_precision 8
timeDesign -postRoute -outDir $out/$stage/setup
timeDesign -postRoute -hold -outDir $out/$stage/hold
set_verify_drc_mode -ignore_trial_route false
verify_drc -limit 1000000 -report $out/$stage/drc.rpt
set connectivity_scope {-type all}
source $scripts/connectivity.tcl
checkPlace $out/$stage/placement.rpt
set_global timing_check_timing_report_all_checks true
foreach {view check} {SS setup FF hold} {
    setAnalysisMode -checkType $check
    check_timing -view $view -check_only {uncons_endpoint no_input_delay loop clock_missing_at_sequential_output} -verbose >> $out/$stage/constraints.rpt
}
setAnalysisMode -checkType setup
set metrics [open $out/$stage/slack_ns.tsv w]
set ns_scale [expr {[get_property [get_designs $top] time_unit_in_second] / 1e-9}]
foreach {check view mode} {setup SS -late hold FF -early} {
    set path [report_timing $mode -view $view -max_paths 1 -collection]
    puts $metrics "$check [expr {[get_property $path slack] * $ns_scale}]"
    report_timing $mode -view $view -max_paths 10 > $out/$stage/${check}_paths.rpt
}
close $metrics
source $scripts/export.tcl
exit
