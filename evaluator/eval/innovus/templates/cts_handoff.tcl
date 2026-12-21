source [file join [file dirname [info script]] common.tcl]
set stage cts_handoff
source $scripts/cts_import.tcl
foreach view {SS FF} {
    update_analysis_view -name $view -latency_file $out/cts_latency/$view.latency.sdc
}
set_propagated_clock [all_clocks]
setAnalysisMode -analysisType onChipVariation -cppr both
# Initialize both timing views before any RCDB is created.
timeDesign -postCTS -reportOnly -outDir $out/$stage/setup
timeDesign -postCTS -reportOnly -hold -outDir $out/$stage/hold
source $scripts/cts_snapshot.tcl
file mkdir $out/cts
saveDesign $out/cts/cts.enc
source $scripts/export.tcl
exit
