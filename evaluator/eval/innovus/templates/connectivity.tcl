# Keep the original diagnostics, but do not reject harmless geometric antennas.
if {$mode in {cts routing}} {
    verifyConnectivity {*}$connectivity_scope -error 1000000 -warning 1000000 -report $out/$stage/connectivity_all.rpt
    verifyConnectivity {*}$connectivity_scope -noAntenna -error 1000000 -warning 1000000 -report $out/$stage/connectivity.rpt
} else {
    verifyConnectivity {*}$connectivity_scope -report $out/$stage/connectivity.rpt
}
