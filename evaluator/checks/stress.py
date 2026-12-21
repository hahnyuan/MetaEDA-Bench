"""Read-only SS/FF fixed-implementation stress using original Innovus database."""
import re,math,shutil
from pathlib import Path
def analyze(out,stagepath,invoke,meta,result,D):
    setup=meta['period']*1000*.10 if meta['design']!='usb-cdc' else 50.
    script=out/'scripts/stress.tcl'
    text='''source [file join [file dirname [info script]] common.tcl]
set stage @STAGE@
restoreDesign $out/$stage/$stage.enc.dat $top
setMultiCpuUsage -localCpu 4
setExtractRCMode -engine postRoute -effortLevel medium
extractRC
setAnalysisMode -analysisType onChipVariation -cppr both
set_interactive_constraint_modes [all_constraint_modes -active]
set_global report_precision 8
set ps_scale [expr {[get_property [get_designs $top] time_unit_in_second] / 1e-12}]
set fp [open $out/measure.tsv w]
foreach level {0 1 2} {
  set su [expr {@SETUP@ * $level / $ps_scale}]
  set ho [expr {2.5 * $level / $ps_scale}]
  if {$level > 0} {
    set_clock_uncertainty -setup $su [get_clocks core]
    set_clock_uncertainty -hold $ho [get_clocks core]
  }
  foreach {view mode check} {SS -late setup FF -early hold} {
    set paths [report_timing $mode -view $view -max_paths 1 -collection]
    set sl [expr {[get_property $paths slack] * $ps_scale}]
    puts $fp "$level $view $check $sl $ps_scale"
    flush $fp
    report_timing $mode -view $view -max_paths 10 > $out/$level-$check.rpt
  }
}
close $fp
exit
'''
    script.write_text(text.replace('@STAGE@',meta['db']).replace('@SETUP@',str(setup)))
    shutil.copy2(script,D/script.name)
    invoke(script,'stress')
    shutil.copy2(out/'measure.tsv',D/'measure.tsv')
    scenarios=[dict(extra_setup_ps=k*setup,extra_hold_ps=k*2.5) for k in range(3)]
    for line in (out/'measure.tsv').read_text().splitlines():
        k,v,c,sl,scale=line.split()
        assert math.isfinite(float(sl)) and float(scale)>0
        scenarios[int(k)][c+'_ps']=float(sl)
        shutil.copy2(out/(k+'-'+c+'.rpt'),D/(k+'-'+c+'.rpt'))
    for row in scenarios:row['pass']=min(row['setup_ps'],row['hold_ps'])>=0
    result['scenarios']=scenarios
    result['base_shift_ps']=max(abs(scenarios[0][k]-meta[k]) for k in ['setup_ps','hold_ps'])
