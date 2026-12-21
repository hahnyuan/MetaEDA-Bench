# Actual integer-DBU shapes, not DEF path order or via-master names.
set shapes {}
foreach net [dbGet top.nets] {
    set name [binary encode hex [encoding convertto utf-8 [dbGet $net.name]]]
    foreach {kind attributes} {
        wires {layer.name box width mask status rule.name}
        pWires {layer.name box mask status rule.name hasTrimMetal boxTrimMetal colorTrimMetal}
        vias {via.botLayer.name via.cutLayer.name via.topLayer.name pt botRects cutRects topRects botMask cutMask topMask status rule.name}
        sWires {layer.name geomType box pts width beginExt endExt mask status shape hasTrimMetal boxTrimMetal colorTrimMetal}
        sVias {via.botLayer.name via.cutLayer.name via.topLayer.name pt botRects cutRects topRects botMask cutMask topMask status shape}
    } {
        foreach object [dbGet -e $net.$kind] {
            set row {}
            foreach attribute $attributes {lappend row [dbGet -d $object.$attribute]}
            lappend shapes "$name\t$kind\t$row"
        }
    }
}
set snapshot [open $out/$stage/import_geometry.tsv w]
puts $snapshot [join [lsort $shapes] \n]
close $snapshot
