# Direct mapped-netlist analysis: no synthesis, retiming or optimization.
if {[catch {
    if {$use_mmmc} {
        read_mmmc inputs/mmmc.tcl
    } else {
        set_db library $libraries
    }
    read_netlist inputs/design.v -top $top
    current_design $top
    if {$use_mmmc} {
        init_design
    } else {
        read_sdc inputs/timing.sdc
    }
    foreach check {-unresolved -multiple_driver -undriven -combo_loops} {
        if {[check_design $check -status]} {
            error "Submitted netlist failed check_design $check"
        }
    }
    check_design > reports/design.rpt
    check_timing_intent > reports/timing_intent.rpt
    report_timing -max_paths 10 > reports/timing.rpt
    report_area -summary > reports/area.rpt
    report_qor > reports/qor.rpt
    report_gates > reports/gates.rpt
    set done [open complete w]
    puts $done complete
    close $done
} message options]} {
    puts stderr "Netlist analysis failed: $message"
    puts stderr [dict get $options -errorinfo]
    exit 1
}
exit 0
