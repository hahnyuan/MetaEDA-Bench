saveNetlist $out/$stage/$stage.v
defOut -netlist -routing $out/$stage/$stage.def
write_sdc -view SS $out/$stage/$stage.sdc
saveDesign $out/$stage/$stage.enc
report_area > $out/$stage/area.rpt
set done [open $out/$stage/complete w]
puts $done complete
close $done
