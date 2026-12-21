"""Versioned geometry scoring for CTS and Routing; electrical failures stay hard."""
from collections import Counter
from pathlib import Path
import math
import re

from physical.clock_tree import tree

VERSION = 'physical-drv-v2'
K = 100


def drc_report(path):
    text = Path(path).read_text()
    summary = re.search(r'Total Violations\s*:\s*(\d+)', text)
    if summary:
        total = int(summary[1])
    elif 'No DRC violations were found' in text or 'No violations found' in text:
        total = 0
    else:
        raise ValueError('Missing DRC completion summary')
    kinds = Counter(re.findall(r'^\s*([A-Za-z][\w-]*):\s*\(', text, re.M))
    if sum(kinds.values()) != total or total >= 1000000:
        raise ValueError('Incomplete or truncated DRC report')
    return dict(drc=total, drc_by_type=dict(sorted(kinds.items())),
                drc_clean=total == 0, shorts=kinds.get('SHORT', 0))


def connectivity_report(path):
    text = Path(path).read_text()
    parts = re.findall(r'Begin Summary(.*?)End Summary', text, re.S)
    return len(parts) == 1 and 'Found no problems or warnings.' in parts[0]


def denominators(design):
    _, clocks, sinks = tree(design)
    nets = design.endpoints()
    return dict(entry=len(sinks), final=sum(map(len, nets.values())),
                routing=sum(len(eps) for net, eps in nets.items() if net not in clocks))


def stage_score(violations, endpoints):
    if endpoints <= 0 or violations < 0:
        raise ValueError('Invalid scoring population or DRC count')
    density = 1000 * violations / endpoints
    return dict(drc=violations, endpoints=endpoints, density_per_1000=density,
                score=1 / (1 + density / K))


def score(kind, sizes, final_drc, entry_drc=None):
    stages = {'final': stage_score(final_drc, sizes['routing' if kind == 'routing' else 'final'])}
    value = stages['final']['score']
    if kind == 'cts':
        stages['entry'] = stage_score(entry_drc, sizes['entry'])
        value = math.sqrt(value * stages['entry']['score'])
    return dict(version=VERSION, k=K, stages=stages, score=value,
                drc_clean=all(s['drc'] == 0 for s in stages.values()))
