source [file join [file dirname [info script]] common.tcl]
set stage cts_input
source $scripts/cts_import.tcl
set_propagated_clock [all_clocks]
source $out/clock_nets.tcl
checkPlace -noCheckPinAccess $out/$stage/placement.rpt
# Select exact database objects; net-name patterns must not omit clock branches.
deselectAll
foreach net $cts_clock_nets {
    set object [dbGetNetByName $net]
    if {$object eq "0x0"} {error "Missing imported clock net: $net"}
    dbSelectObj $object
}
set connectivity_scope {-selected}
source $scripts/connectivity.tcl
deselectAll
# Candidates contain only regular clock wires: check against all other shapes,
# including PG, IO and cell obstacles, rather than selected-clock pairs only.
set_verify_drc_mode -ignore_trial_route false
verify_drc -check_only regular -limit 1000000 -report $out/$stage/drc.rpt
setAnalysisMode -analysisType onChipVariation -cppr both
setExtractRCMode -engine postRoute -effortLevel medium
extractRC
source $scripts/cts_snapshot.tcl
source $scripts/export.tcl
# Keep read-only reporting view changes out of the downstream routing database.
source $scripts/clock_quality.tcl
exit
