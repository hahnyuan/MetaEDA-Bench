# DEF may reorder paths or attach a via to a different incident segment.
# Compare actual per-net geometry in integer DBU, including patches and vias.
set shapes {}
foreach net [dbGet top.nets] {
    set name [dbGet $net.name]
    foreach {kind attributes} {
        wires {layer.name box width mask status rule.name}
        pWires {layer.name box mask status rule.name hasTrimMetal boxTrimMetal colorTrimMetal}
        vias {via.name pt botRects cutRects topRects botMask cutMask topMask status rule.name}
    } {
        foreach object [dbGet -e $net.$kind] {
            set row [list $name $kind]
            foreach attribute $attributes {
                lappend row [dbGet -d $object.$attribute]
            }
            lappend shapes $row
        }
    }
}
set snapshot [open $out/$stage/geometry.txt w]
puts $snapshot [join [lsort $shapes] \n]
close $snapshot
