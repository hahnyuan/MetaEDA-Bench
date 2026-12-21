# Read-only clock electrical checks; use effective Liberty constraints per view.
set_analysis_view -setup {SS FF} -hold FF
setAnalysisMode -checkType setup
set_global report_precision 8
foreach view {SS FF} {
    report_constraint -view $view -clock -drv_violation_type max_transition -drv_fields {pin max_transition transition_actual transition_slack net_fanout} -drv_output_format csv -max_pins_per_drv 1000000 > $out/$stage/${view}_transition.csv
    set mode [expr {$view eq "SS" ? "-late" : "-early"}]
    report_clock_timing -view $view -type summary $mode > $out/$stage/${view}_clock.rpt
}
set_analysis_view -setup SS -hold FF
