"""Physical acceptance; tool completion alone is never a passing result."""
import gzip
import math
from pathlib import Path
import re
from physical.def_file import Def, constant_ports
from physical.scoring import drc_report, connectivity_report


def placement_legal(path):
    text = Path(path).read_text()
    return ('## No violations found ##' in text and
            re.search(r'Number of Unplaced Instances = 0\b', text) is not None)


def read_metrics(directory, *, continuous=False):
    directory = Path(directory)
    slack = dict((k, float(v)) for k, v in
                 (line.split() for line in (directory/'slack_ns.tsv').read_text().splitlines()))
    if set(slack) != {'setup', 'hold'} or not all(map(math.isfinite, slack.values())):
        raise ValueError('Missing or non-finite setup/hold timing')
    drc = (directory/'drc.rpt').read_text()
    count = re.search(r'Total Violations\s*:\s*(\d+)', drc)
    if count:
        violations = int(count[1])
    elif 'No DRC violations were found' in drc or 'No violations found' in drc:
        violations = 0
    else:
        raise ValueError('Missing DRC completion summary')
    details = drc_report(directory/'drc.rpt') if continuous else {}
    connectivity = (connectivity_report(directory/'connectivity.rpt') if continuous else
                    'Found no problems or warnings.' in (directory/'connectivity.rpt').read_text())
    legal = placement_legal(directory/'placement.rpt')
    constraints = (directory/'constraints.rpt').read_text()
    design = Def.read(directory/(directory.name+'.def'))
    constants = constant_ports(design)
    warnings = re.findall(r'\|\s*(\S+)\s*\|\s*([^|]+?)\s*\|\s*(SS|FF)\s*\|', constraints)
    covered = all(message.strip() == 'Unconstrained signal arriving at end point' and pin in constants
                  for pin, message, view in warnings)
    summary_counts = re.findall(r'\|\s*([a-z_]+)\s*\|[^|]*\|\s*(\d+)\s*\|', constraints)
    covered &= sum(int(n) for _, n in summary_counts) == len(warnings)
    covered &= constraints.count('TIMING CHECK SUMMARY') == 2
    totals = {}
    for check in ('setup', 'hold'):
        files = list((directory/check).glob('*.summary.gz'))
        if len(files) != 1:
            raise ValueError(f'Missing {check} summary')
        report = gzip.open(files[0], 'rt').read()
        totals[check] = float(re.search(r'TNS \(ns\):\|\s*([\d.eE+-]+)', report)[1])
        if int(re.search(r'All Paths:\|\s*(\d+)', report)[1]) <= 0:
            raise ValueError('No timing paths analyzed')
    hard = dict(timing=all(v >= 0 for v in slack.values()) and all(v == 0 for v in totals.values()),
                connectivity=connectivity, placement_legal=legal, timing_covered=covered,
                no_shorts=details.get("shorts", 0) == 0)
    details.pop("drc", None)
    return dict(**details, hard_gates=hard, slack_ns=slack, tns_ns=totals, drc=violations, connectivity=connectivity,
                placement_legal=legal, timing_covered=covered, constant_ports=sorted(constants),
                pass_physical=all(hard.values()) and (continuous or violations == 0))
