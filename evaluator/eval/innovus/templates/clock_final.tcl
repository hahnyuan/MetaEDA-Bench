source [file join [file dirname [info script]] common.tcl]
set stage clock_final
restoreDesign $out/route/route.enc.dat $top
setMultiCpuUsage -localCpu 16
setExtractRCMode -engine postRoute -effortLevel medium
extractRC
source $scripts/clock_quality.tcl
set done [open $out/$stage/complete w]
puts $done complete
close $done
exit
