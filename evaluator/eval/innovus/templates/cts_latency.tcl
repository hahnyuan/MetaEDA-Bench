source [file join [file dirname [info script]] common.tcl]
set stage cts_latency
# Start from the original ideal-clock SDC, never another tree's latency.
source $scripts/cts_import.tcl
setExtractRCMode -engine postRoute -effortLevel medium
extractRC
update_io_latency -source -verbose
source $scripts/cts_snapshot.tcl
source $scripts/export.tcl
foreach view {SS FF} {
    file copy $out/$stage/$stage.enc.dat/mmmc/views/$view/latency.sdc $out/$stage/$view.latency.sdc
}
exit
