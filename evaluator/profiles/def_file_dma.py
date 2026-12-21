"""Read the standard DEF records used by the fixed ASAP7 benchmark.

Keep routing tokens intact: comparisons must not silently discard geometry.
Innovus remains the syntax, physical connectivity and DRC authority.
"""
from collections import defaultdict
from dataclasses import dataclass, field
from pathlib import Path
import re

LEX = re.compile(r'"(?:\\.|[^"\\])*"|[();+]|[^\s();+]+')


def tokens(text):
    return tuple(LEX.findall(re.sub(r'(?m)^\s*#.*$', '', text)))


def name(token):
    return re.sub(r'\\(.)', r'\1', token)


@dataclass
class Def:
    text: str
    _sections: dict = field(default_factory=dict, init=False, repr=False)

    def __post_init__(self):
        for pattern in (r'(?m)^\s*DESIGN\s+\S+\s*;',
                        r'(?m)^\s*UNITS\s+DISTANCE\s+MICRONS\s+[1-9]\d*\s*;',
                        r'(?m)^\s*DIEAREA\s+[^;]+;', r'(?m)^\s*END DESIGN\s*$'):
            if len(re.findall(pattern, self.text)) != 1:
                raise ValueError('Missing or duplicate DEF design/units/die/end header')

    @classmethod
    def read(cls, path):
        return cls(Path(path).read_text())

    def section(self, section):
        if section in self._sections:
            return self._sections[section]
        m = re.search(rf'(?ms)^\s*{section}\s+(\d+)\s*;(.*?)^\s*END\s+{section}\s*$', self.text)
        if not m:
            return {}
        result = {}
        for record in m[2].split(';'):
            t = tokens(record)
            if not t:
                continue
            if t[0] != '-' or len(t) < 2 or name(t[1]) in result:
                raise ValueError(f'Malformed/duplicate {section} record')
            result[name(t[1])] = t[2:]
        if len(result) != int(m[1]):
            raise ValueError(f'{section} count does not match records')
        self._sections[section] = result
        return result

    def statements(self, keyword):
        return sorted(tokens(m[1]) for m in re.finditer(
            rf'(?ms)^\s*{keyword}\s+([^;]*);', self.text))

    @property
    def units(self):
        return int(re.search(r'UNITS\s+DISTANCE\s+MICRONS\s+(\d+)', self.text)[1])

    @property
    def design(self):
        return name(re.search(r'(?m)^\s*DESIGN\s+(\S+)\s*;', self.text)[1])

    @property
    def core(self):
        # Canonical environment floorplan uses a fixed 1.08 um die margin.
        t = self.statements('DIEAREA')[0]
        coords = [int(x) for x in t if re.fullmatch(r'-?\d+', x)]
        if len(coords) != 4 or coords[:2] != [0, 0]:
            raise ValueError('Require a rectangular die with origin (0, 0)')
        return (coords[2]/self.units-2.16, coords[3]/self.units-2.16)

    @property
    def cells(self):
        return {n: name(t[0]) for n, t in self.section('COMPONENTS').items()}

    def endpoints(self):
        result = {}
        used = set()
        for net, t in self.section('NETS').items():
            t = t[:t.index('+')] if '+' in t else t
            eps = []
            i = 0
            while i < len(t):
                if t[i] != '(' or i+3 >= len(t) or t[i+3] != ')':
                    raise ValueError(f'Unsupported NETS connection syntax: {net}')
                ep = (name(t[i+1]), name(t[i+2])); i += 4
                if ep in used:
                    raise ValueError(f'Pin connected more than once: {ep}')
                used.add(ep); eps.append(ep)
            result[net] = frozenset(eps)
        return result

    def without_signal_routes(self, *, preserve_clocks=True):
        records = self.section('NETS')
        block = re.search(r'(?ms)^\s*NETS\s+\d+\s*;(.*?)^\s*END NETS\s*$', self.text)[1]
        raw_names = {name(k): k for k in re.findall(r'(?m)^\s*-\s+(\S+)', block)}
        lines = []
        for n, t in records.items():
            # When requested, keep clock wires. Otherwise truncate at the first route clause.
            if not preserve_clocks or not any(t[i:i+2] == ('USE', 'CLOCK') for i in range(len(t)-1)):
                for i in range(len(t)-1):
                    if t[i] == '+' and t[i+1] in ('ROUTED', 'FIXED', 'COVER', 'SHIELD'):
                        t = t[:i]; break
            original = raw_names[n]
            lines.append('- '+original+' '+' '.join(t)+' ;')
        block = f'NETS {len(lines)} ;\n'+'\n'.join(lines)+'\nEND NETS'
        return re.sub(r'(?ms)^\s*NETS\s+\d+\s*;.*?^\s*END NETS\s*$', block, self.text)


def clock_objects(design):
    nets = design.endpoints(); cells = design.cells
    clock_nets = {n for n, e in nets.items() if ('PIN', 'clk') in e}
    clocks = set()
    changed = True
    while changed:
        changed = False
        for n in list(clock_nets):
            for inst, pin in nets[n]:
                if inst in cells and cells[inst].startswith(('BUF', 'INV', 'HB1x', 'HB2x', 'HB3x', 'HB4x')) and pin == 'A':
                    clocks.add(inst)
                    for other, endpoints in nets.items():
                        if (inst, 'Y') in endpoints and other not in clock_nets:
                            clock_nets.add(other); changed = True
    sequential = {n for n, c in cells.items() if c.startswith(('DFF', 'SDF'))}
    return clocks | sequential, clock_nets


def canonical_power(text):
    """Remove only M1 FOLLOWPIN rectangles fully covered on the same net.

    Repeated sroute may export these duplicates; Innovus drops them on import.
    Normalize both power grids before comparing the remaining geometry.
    """
    pattern = (r'NEW\s+M1\s+(\d+)\s+\+\s+SHAPE\s+FOLLOWPIN\s+'
               r'\(\s*(-?\d+)\s+(-?\d+)\s*\)\s*\(\s*(-?\d+)\s+\*\s*\)')
    section = re.search(r'(?ms)^\s*SPECIALNETS\s+\d+\s*;(.*?)^\s*END SPECIALNETS\s*$', text)
    def normalize(match):
        record = match[0]
        rails = list(re.finditer(pattern, record))
        remove = set()
        for i, rail in enumerate(rails):
            width, x1, y, x2 = map(int, rail.groups())
            for j, other in enumerate(rails):
                w, a, b, c = map(int, other.groups())
                if i != j and (width, y) == (w, b) and a <= x1 <= x2 <= c:
                    if (a, c) != (x1, x2) or j < i:
                        remove.add(rail.start()); break
        return re.sub(pattern, lambda m: '' if m.start() in remove else m[0], record)
    body = re.sub(r'(?ms)^\s*-\s+[^;]+;', normalize, section[1])
    return text[:section.start(1)]+body+text[section.end(1):]


def power_routes(design):
    """Compare every PG path, independent of DEF serialization order."""
    result = {}
    statuses = {'ROUTED', 'FIXED', 'COVER', 'SHIELD'}
    records = design.section('SPECIALNETS')
    if records:
        records = Def(canonical_power(design.text)).section('SPECIALNETS')
    for net, record in records.items():
        starts = [i for i in range(len(record)-1)
                  if record[i] == '+' and record[i+1] in statuses]
        if not starts:
            result[net] = (record, (), ()); continue
        first = starts[0]
        end = next((i for i in range(first, len(record)-1)
                    if record[i:i+2] == ('+', 'USE')), len(record))
        paths = []; status = record[first+1]; start = first+2; i = start
        while i < end:
            if record[i] == 'NEW':
                paths.append((status, record[start:i])); start = i+1
            elif record[i] == '+' and i+1 < end and record[i+1] in statuses:
                paths.append((status, record[start:i]))
                status = record[i+1]; start = i+2; i += 1
            i += 1
        paths.append((status, record[start:end]))
        result[net] = (record[:first], tuple(sorted(paths)), record[end:])
    return result


def physical_invariants(before, after, kind, *, geometry_verified=False):
    if before.design != after.design or before.units != after.units:
        raise ValueError('Design name or DEF units changed')
    for field in ('DIEAREA', 'ROW', 'TRACKS'):
        if before.statements(field) != after.statements(field):
            raise ValueError(f'Frozen {field} changed')
    if not geometry_verified and power_routes(before) != power_routes(after):
        raise ValueError('Frozen SPECIALNETS changed')
    for section in ('PINS', 'NONDEFAULTRULES', 'BLOCKAGES', 'REGIONS', 'GROUPS'):
        if before.section(section) != after.section(section):
            raise ValueError(f'Frozen {section} changed')
    old_vias, new_vias = before.section('VIAS'), after.section('VIAS')
    _, clocks = clock_objects(before)
    frozen_records = [*before.section('SPECIALNETS').values(), *before.section('PINS').values(),
                      *(before.section('NETS')[n] for n in clocks)]
    frozen_vias = {word for record in frozen_records for word in record if word in old_vias}
    if geometry_verified:
        frozen_vias = {word for record in before.section('PINS').values() for word in record if word in old_vias}
    if any(new_vias.get(n) != old_vias[n] for n in frozen_vias):
        raise ValueError('Via definition used by frozen power, pins or clocks changed')
    old, new = before.section('COMPONENTS'), after.section('COMPONENTS')
    if kind == 'routing':
        if old != new or before.endpoints() != after.endpoints():
            raise ValueError('Routing changed cells, placement or logical connectivity')
    else:
        frozen, _ = clock_objects(before)
        if any(old[n] != new.get(n) for n in frozen):
            raise ValueError('Clock cells or DFFs changed')
    a, b = before.section('NETS'), after.section('NETS')
    def clock_record(record):
        # WEIGHT guides optimization and is not clock geometry/connectivity.
        return tokens(re.sub(r'\+ WEIGHT \S+', '', ' '.join(record)))
    if not geometry_verified and any(clock_record(a[n]) != clock_record(b.get(n, ())) for n in clocks):
        raise ValueError('Frozen clock wiring changed')


def routing_layers(design):
    for net, record in design.section('NETS').items():
        for i, word in enumerate(record[:-1]):
            if word in ('ROUTED', 'FIXED', 'COVER', 'NEW'):
                if record[i+1] not in {f'M{n}' for n in range(2, 8)}:
                    raise ValueError(f'Signal routing outside M2–M7: {net}')
        for word in record:
            if re.fullmatch(r'VIA\d\d', word) and max(map(int, word[-2:])) > 7:
                raise ValueError(f'Signal via exceeds M7: {net}')
            via = design.section('VIAS').get(word, ())
            for i, token in enumerate(via[:-1]):
                if token == 'RECT' and re.fullmatch(r'[MV]\d+', via[i+1]):
                    layer = via[i+1]
                    if int(layer[1:]) > (7 if layer[0] == 'M' else 6):
                        raise ValueError(f'Explicit signal via exceeds M7: {net}')
            if 'LAYERS' in via:
                i = via.index('LAYERS')
                if any(x not in {f'M{n}' for n in range(1, 8)} for x in (via[i+1], via[i+3])):
                    raise ValueError(f'Generated signal via exceeds M7: {net}')


def constant_ports(design):
    nets, cells = design.endpoints(), design.cells
    pins = {ep: n for n, endpoints in nets.items() for ep in endpoints}
    const = {n for n, eps in nets.items()
             if any((cells.get(inst, '').startswith('TIEHIx') and pin == 'H') or
                    (cells.get(inst, '').startswith('TIELOx') and pin == 'L') for inst, pin in eps)}
    while True:
        additions = {pins[inst, 'Y'] for inst, cell in cells.items()
                     if cell.startswith(('BUFx', 'HB1x', 'HB2x', 'HB3x', 'HB4x', 'INVx')) and
                     pins.get((inst, 'A')) in const and (inst, 'Y') in pins}
        if additions <= const:
            break
        const |= additions
    return {pin for n in const for inst, pin in nets[n] if inst == 'PIN'}


def placement_pins(before, after):
    a, b = before.section('PINS'), after.section('PINS')
    if a.keys() != b.keys():
        raise ValueError('Placement changed top-level ports')
    for pin in a:
        for field in ('NET', 'DIRECTION', 'USE'):
            value = lambda record: record[record.index(field)+1] if field in record else None
            if value(a[pin]) != value(b[pin]):
                raise ValueError(f'Placement changed port {pin} {field}')
        layers = [b[pin][i+1] for i, word in enumerate(b[pin][:-1]) if word == 'LAYER']
        if not layers or any(layer not in ('M2', 'M3') for layer in layers):
            raise ValueError(f'I/O pin must use M2/M3: {pin}')
