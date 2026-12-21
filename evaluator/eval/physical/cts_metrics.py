"""Clock-specific physical and library transition acceptance."""
import csv
from collections import Counter, defaultdict
import math
from pathlib import Path
import re
from physical.metrics import placement_legal
from physical.def_file import Def
from common import digest
from physical.scoring import drc_report, connectivity_report


def geometry(path):
    """Canonical metal coverage: timing initialization may split overlapping wires."""
    wires = defaultdict(list)
    other = []
    for line in Path(path).read_text().splitlines():
        match = re.fullmatch(r'(.*?) wires (\S+) \{\{(-?\d+) (-?\d+) (-?\d+) (-?\d+)\}\} (.*)', line)
        if match:
            wires[match[1], match[2], match[7]].append(tuple(map(int, match.group(3, 4, 5, 6))))
        else:
            other.append(line)
    coverage = {}
    for key, rectangles in wires.items():
        events = defaultdict(list)
        for x1, y1, x2, y2 in rectangles:
            events[x1].append((1, (y1, y2)))
            events[x2].append((-1, (y1, y2)))
        active = Counter()
        slabs = []
        xs = sorted(events)
        for i, x in enumerate(xs[:-1]):
            for sign, interval in events[x]:
                active[interval] += sign
                if active[interval] == 0:
                    del active[interval]
            merged = []
            for y1, y2 in sorted(active):
                if merged and y1 <= merged[-1][1]:
                    merged[-1] = (merged[-1][0], max(y2, merged[-1][1]))
                else:
                    merged.append((y1, y2))
            if not merged:
                continue
            if slabs and slabs[-1][1] == x and slabs[-1][2] == merged:
                slabs[-1] = (slabs[-1][0], xs[i+1], merged)
            else:
                slabs.append((x, xs[i+1], merged))
        coverage[key] = slabs
    return coverage, sorted(other)


def check_clock_snapshot(before, after):
    """Timing initialization must preserve the imported candidate, including wires."""
    a, b = Def.read(before), Def.read(after)
    for section in ('COMPONENTS', 'SPECIALNETS', 'PINS', 'VIAS',
                    'NONDEFAULTRULES', 'BLOCKAGES', 'REGIONS', 'GROUPS'):
        if a.section(section) != b.section(section):
            raise ValueError(f'CTS timing initialization changed {section}')
    for statement in ('DESIGN', 'UNITS', 'DIEAREA', 'ROW', 'TRACKS'):
        if a.statements(statement) != b.statements(statement):
            raise ValueError(f'CTS timing initialization changed {statement}')
    if a.endpoints() != b.endpoints():
        raise ValueError('CTS timing initialization changed connectivity')
    if geometry(Path(before).parent/'geometry.txt') != geometry(Path(after).parent/'geometry.txt'):
        raise ValueError('CTS timing initialization changed routing geometry')


def clock_latency(directory):
    """Record the tool-generated per-view source latencies, in ns."""
    result = {}
    for view, bound in (('SS', 'max'), ('FF', 'min')):
        path = Path(directory)/f'{view}.latency.sdc'
        values = {}
        for line in path.read_text().splitlines():
            match = re.match(r'set_clock_latency -source -(early|late) -(min|max)\s+(?:-(rise|fall)\s+)?(\S+)', line)
            if match:
                side, limit, edge, value = match.groups()
                value = float(value)
                if limit != bound or not math.isfinite(value):
                    raise ValueError(f'Invalid {view} source latency')
                for transition in ((edge,) if edge else ('rise', 'fall')):
                    values[f'{side}_{transition}'] = value
        if set(values) != {'early_rise', 'late_rise', 'early_fall', 'late_fall'}:
            raise ValueError(f'Missing {view} source latency values')
        result[view] = dict(source_latency_ns=values, sha256=digest(path))
    return result


def clock_quality(directory):
    result={}
    for view in ('SS','FF'):
        path=Path(directory)/f'{view}_transition.csv'
        rows=list(csv.reader(path.read_text().splitlines()))
        values=[]
        for row in rows:
            while row and row[-1]=='':row.pop()
            if len(row)==5:
                try:limit,actual,slack,fanout=map(float,row[1:])
                except ValueError:continue
                if not all(map(math.isfinite,(limit,actual,slack,fanout))):
                    raise ValueError('Non-finite clock electrical report')
                values.append(dict(pin=row[0],limit=limit,actual=actual,slack=slack,fanout=fanout))
        if not values:
            raise ValueError(f'Missing clock transition checks in {path}')
        if min(r['slack'] for r in values)<0:
            raise ValueError(f'{view} clock transition exceeds effective library limit')
        result[view]=values
    return result


def check_entry(directory):
    directory=Path(directory)
    if not placement_legal(directory/'placement.rpt'):
        raise ValueError('CTS submission has illegal placement')
    if not connectivity_report(directory/'connectivity.rpt'):
        raise ValueError('CTS clock connectivity is incomplete')
    details = drc_report(directory/'drc.rpt')
    if details['shorts']:
        raise ValueError('CTS clock geometry has shorts or out-of-die shapes')
    return dict(placement_legal=True, clock_connectivity=True,
                clock_drc=details['drc'], **details, transition=clock_quality(directory))
