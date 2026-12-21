create_library_set -name SS -timing $libs_SS
create_library_set -name FF -timing $libs_FF
create_rc_corner -name RC
create_timing_condition -name SS -library_sets SS
create_delay_corner -name SS -timing_condition SS -rc_corner RC
create_timing_condition -name FF -library_sets FF
create_delay_corner -name FF -timing_condition FF -rc_corner RC
create_constraint_mode -name FUNC -sdc_files $sdc
create_analysis_view -name SS -constraint_mode FUNC -delay_corner SS
create_analysis_view -name FF -constraint_mode FUNC -delay_corner FF
set_analysis_view -setup SS -hold FF
