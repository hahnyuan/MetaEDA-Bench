# Variables are supplied by the generated run.tcl beside this snapshot.
if {[catch {
    set_db syn_generic_effort high
    set_db syn_map_effort high
    set_db syn_opt_effort high
    if {$use_mmmc} {
        read_mmmc inputs/mmmc.tcl
    } else {
        set_db library $libraries
    }
    read_hdl -sv -define $defines $netlist
    elaborate $top
    current_design $top
    set_db [current_design] .retime $retime
    foreach pattern $protect_modules {
        set boundaries [get_db modules $pattern]
        if {[llength $boundaries] == 0} {
            error "No elaborated module matches protected boundary: $pattern"
        }
        set_db $boundaries .retime_hard_region true
        set_db $boundaries .ungroup_ok false
        set_db $boundaries .auto_ungroup_ok false
        set_db $boundaries .boundary_opto strict_no
    }
    if {$use_mmmc} {
        init_design
    } else {
        read_sdc $sdc
    }
    syn_generic
    syn_map
    syn_opt
    write_hdl -mapped > outputs/mapped.v
    if {$use_mmmc} {
        write_sdc -view $setup_view > outputs/mapped.sdc
        cd outputs
        write_mmmc -dir .
        cd ..
        report_analysis_views > reports/analysis_views.rpt
    } else {
        write_sdc > outputs/mapped.sdc
    }
    report_timing -max_paths 10 > reports/timing.rpt
    report_area > reports/area.rpt
    report_gates > reports/gates.rpt
    report_qor > reports/qor.rpt
    set done [open complete w]
    puts $done complete
    close $done
} message options]} {
    puts stderr "Synthesis failed: $message"
    puts stderr [dict get $options -errorinfo]
    exit 1
}
exit 0
