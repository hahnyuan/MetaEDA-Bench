"""Restricted physical ECO: preserve original logic after buffer contraction."""
from collections import defaultdict
import re


def family(cell):
    m = re.fullmatch(r'(.+?)x[\d.p]+f?_ASAP7_75t_(R|L|SL)', cell)
    if not m:
        raise ValueError(f'Unsupported ECO cell: {cell}')
    return m[1]


def signature(design):
    cells = design.cells
    nets = design.endpoints()
    parent = {n: n for n in nets}
    pins = {ep: n for n, endpoints in nets.items() for ep in endpoints}

    def root(n):
        while parent[n] != n:
            parent[n] = parent[parent[n]]; n = parent[n]
        return n

    buffers = {n for n, c in cells.items() if c.startswith(('BUFx', 'HB1x', 'HB2x', 'HB3x', 'HB4x'))}
    for inst in buffers:
        if (inst, 'A') not in pins or (inst, 'Y') not in pins:
            raise ValueError(f'Unconnected ECO buffer: {inst}')
        a, y = root(pins[inst, 'A']), root(pins[inst, 'Y'])
        if a == y:
            raise ValueError(f'Buffer feedback cycle: {inst}')
        parent[y] = a
    groups = defaultdict(set)
    for n, endpoints in nets.items():
        groups[root(n)].update(ep for ep in endpoints if ep[0] not in buffers)
    logic = {n: family(c) for n, c in cells.items()
             if n not in buffers and not c.startswith('FILLER')}
    return logic, frozenset(frozenset(x) for x in groups.values() if x)


def check_eco(before, after, allowed_cells):
    unknown = set(after.cells.values()) - set(allowed_cells) - {'FILLERxp5_ASAP7_75t_R'}
    if unknown:
        raise ValueError(f'Cells outside fixed PDK: {sorted(unknown)}')
    if signature(before) != signature(after):
        raise ValueError('ECO changed logic, original instance identities, or pin connectivity')
