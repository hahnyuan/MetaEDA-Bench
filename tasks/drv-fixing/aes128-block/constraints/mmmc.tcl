set bundle [file dirname [info script]]
create_library_set -name SS -timing $libs_SS
create_library_set -name FF -timing $libs_FF
create_rc_corner -name RC -qrc_tech $qrc
foreach view {SS FF} {
    create_timing_condition -name $view -library_sets $view
    create_delay_corner -name $view -timing_condition $view -rc_corner RC
}
create_constraint_mode -name FUNC -sdc_files $bundle/FUNC.sdc
foreach view {SS FF} {
    create_analysis_view -name $view -constraint_mode FUNC -delay_corner $view -latency_file $bundle/$view.latency.sdc
}
set_analysis_view -setup SS -hold FF
