source [file join [file dirname [info script]] common.tcl]
loadLefFile {*}$lefs
loadDefFile $candidate
saveNetlist $out/extract/design.v
if {$mode in {cts routing}} {
    set stage extract
    defOut -netlist -routing $out/$stage/$stage.def
    source $scripts/import_geometry.tcl
}
set done [open $out/extract/complete w]
puts $done complete
close $done
exit
