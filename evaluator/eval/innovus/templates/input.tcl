source [file join [file dirname [info script]] common.tcl]
set stage input
loadLefFile {*}$lefs
loadDefFile $frozen_input
defOut -netlist -routing $out/$stage/$stage.def
source $scripts/import_geometry.tcl
set done [open $out/$stage/complete w]
puts $done complete
close $done
exit
