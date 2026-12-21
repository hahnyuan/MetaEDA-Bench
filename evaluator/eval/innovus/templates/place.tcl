source [file join [file dirname [info script]] common.tcl]
set stage place
file mkdir $out/$stage
setMultiCpuUsage -localCpu 8
setLibraryUnit -time 1ps -cap 1fF
set init_verilog $out/syn/syn.v
set init_top_cell $top
set init_lef_file $lefs
set init_pwr_net VDD
set init_gnd_net VSS
set sdc $out/syn/syn.sdc
set init_mmmc_version 2
set init_mmmc_file $scripts/mmmc.tcl
init_design
update_rc_corner -name RC -qrc_tech $qrc
setDesignMode -process 7 -bottomRoutingLayer 2 -topRoutingLayer 7
if {[llength $core]} {
    floorPlan -site $site -s {*}$core 1.08 1.08 1.08 1.08
} else {
    floorPlan -site $site -r 1.0 $density 1.08 1.08 1.08 1.08
}
add_tracks -honor_pitch
globalNetConnect VDD -type pgpin -pin VDD -inst *
globalNetConnect VSS -type pgpin -pin VSS -inst *
globalNetConnect VDD -type tiehi -inst *
globalNetConnect VSS -type tielo -inst *
# M1/M2 rails and orthogonal M3-M8 mesh; PG top M8 > signal top M7.
addRing -nets {VDD VSS} -type core_rings -follow core -layer {top M8 bottom M8 left M7 right M7} -width 0.288 -spacing 0.16 -offset 0.16 -snap_wire_center_to_grid Grid
sroute -connect corePin -nets {VDD VSS} -layerChangeRange {M1 M1} -allowLayerChange 0
setAddStripeMode -stacked_via_bottom_layer M1 -stacked_via_top_layer M2
setViaGenMode -ignore_viarule_enclosure true
addStripe -nets {VDD VSS} -layer M2 -direction horizontal -width 0.018 -spacing 0.252 -set_to_set_distance 0.54 -start_offset -0.009 -stop_offset -0.009
editPowerVia -bottom_layer M1 -top_layer M2 -add_vias 1 -orthogonal_only 0
setViaGenMode -ignore_viarule_enclosure false
foreach {layer bottom direction width pitch offset} {
    M3 M2 vertical   0.234 3.60 0.063
    M4 M3 horizontal 0.216 4.80 0.084
    M5 M4 vertical   0.216 4.80 0.084
    M6 M5 horizontal 0.288 6.40 0.112
    M7 M6 vertical   0.288 6.40 0.112
    M8 M7 horizontal 0.16  6.40 0.112
} {
    setAddStripeMode -stacked_via_bottom_layer $bottom -stacked_via_top_layer $layer -extend_to_closest_target ring
    addStripe -nets {VDD VSS} -layer $layer -direction $direction -width $width -spacing $width -set_to_set_distance $pitch -start_offset $offset -snap_wire_center_to_grid Grid
}
editTrim -nets {VDD VSS} -layers {M2 M3 M4 M5 M6 M7 M8}
setPinConstraint -cell $top -side all -layer {M2 M3}
setPlaceMode -place_global_place_io_pins true
setNanoRouteMode -routeBottomRoutingLayer 2 -routeTopRoutingLayer 7 -routeWithViaInPin true
setTieHiLoMode -cell {TIEHIx1_ASAP7_75t_R TIELOx1_ASAP7_75t_R}
saveNetlist $out/place/input.v
defOut -netlist -routing $out/place/input.def
if {$mode eq "floorplan"} {
    source $scripts/export.tcl
    exit
}
if {$mode eq "placement"} {
    defIn $candidate
    setPlaceMode -place_global_place_io_pins false
    dbSet top.terms.pStatus fixed
    checkPlace $out/place/pin_access.rpt
    checkPlace $out/place/placement.rpt -noCheckPinAccess
} else {
    place_opt_design
    addTieHiLo
    refinePlace
}
# Keep rails on empty rows: CTS/postRoute may place new cells there.
verify_drc -ignore_trial_route -limit 1000000 -report $out/$stage/drc.rpt
verifyConnectivity -type special -report $out/$stage/connectivity.rpt
timeDesign -preCTS -outDir $out/$stage/timing
source $scripts/export.tcl
exit
