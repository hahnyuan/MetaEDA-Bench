"""Clock-only DEF reconstruction and strict CTS submission boundaries."""
from collections import deque
import re
from physical.def_file import Def, name, tokens, power_routes


def clock_cell(cell):
    return re.fullmatch(r'(?:BUF|INV|HB[1-4])x[\d.p]+f?_ASAP7_75t_(?:R|L|SL)', cell) is not None


def tree(design):
    nets, cells = design.endpoints(), design.cells
    pins = {ep: net for net, eps in nets.items() for ep in eps}
    root = pins.get(('PIN', 'clk'))
    if root is None:
        raise ValueError('Missing logical clock root')
    queue = deque([(root, 0)]); visited = {}; buffers = set(); sinks = {}
    while queue:
        net, polarity = queue.popleft()
        if net in visited:
            raise ValueError('Clock cycle or multiple driver paths')
        visited[net] = polarity
        drivers = []
        for inst, pin in nets[net]:
            if (inst, pin) == ('PIN', 'clk') or (clock_cell(cells.get(inst, '')) and pin == 'Y'):
                drivers.append((inst, pin))
            elif clock_cell(cells.get(inst, '')) and pin == 'A':
                if (inst, 'Y') not in pins:
                    raise ValueError('Clock buffer has no output')
                buffers.add(inst)
                queue.append((pins[inst, 'Y'], polarity ^ cells[inst].startswith('INV')))
            elif cells.get(inst, '').startswith(('DFF', 'SDF')) and pin == 'CLK':
                sinks[inst, pin] = polarity
            else:
                raise ValueError(f'Unexpected clock endpoint: {inst}/{pin}')
        if len(drivers) != 1:
            raise ValueError('Clock net must have exactly one driver')
        if len(nets[net]) < 2:
            raise ValueError('Dangling clock branch')
    required = {(inst, 'CLK') for inst, cell in cells.items() if cell.startswith(('DFF', 'SDF'))}
    if set(sinks) != required or not sinks or any(sinks.values()):
        raise ValueError('Clock sinks are missing or have incorrect polarity')
    return buffers, set(visited), sinks


def replace_section(text, section, records):
    body = f'{section} {len(records)} ;\n'+'\n'.join('- '+key+' '+' '.join(record)+' ;' for key, record in records)+'\nEND '+section
    return re.sub(rf'(?ms)^\s*{section}\s+\d+\s*;.*?^\s*END {section}\s*$',lambda _:body,text)


def raw_records(design, section):
    match = re.search(rf'(?ms)^\s*{section}\s+\d+\s*;(.*?)^\s*END {section}\s*$',design.text)
    return [(t[1], t[2:]) for r in match[1].split(';') if (t:=tokens(r))]


def strip(design, *, remove_tree):
    buffers, clocks, sinks = tree(design)
    removed = {n for n,c in design.cells.items() if c.startswith('FILLER')}
    if remove_tree:
        removed |= buffers
    text = design.without_signal_routes(preserve_clocks=not remove_tree)
    d = Def(text)
    text = replace_section(text, 'COMPONENTS', [(n,r) for n,r in raw_records(d,'COMPONENTS') if name(n) not in removed])
    if remove_tree:
        root = next(n for n,e in design.endpoints().items() if ('PIN','clk') in e)
        raw_names = {name(n):n for n,_ in raw_records(design,'COMPONENTS')}
        records = []
        for n,r in raw_records(d,'NETS'):
            if name(n) == root:
                r = ('(', 'PIN', 'clk', ')', *[word for inst,pin in sorted(sinks) for word in ('(',raw_names[inst],pin,')')], '+','USE','CLOCK')
            elif name(n) in clocks:
                continue
            records.append((n,r))
        text = replace_section(text,'NETS',records)
    # PG geometry stays unchanged; remove only connections to deleted instances.
    records=[]
    for n,r in raw_records(d,'SPECIALNETS'):
        clean=[];i=0
        while i<len(r):
            if r[i]=='(' and i+3<len(r) and r[i+3]==')' and name(r[i+1]) in removed:
                i+=4
            else:
                clean.append(r[i]);i+=1
        records.append((n,tuple(clean)))
    return Def(replace_section(text,'SPECIALNETS',records))


def check_cts(before, after, allowed_cells, *, geometry_verified=False):
    if before.design != after.design or before.units != after.units:
        raise ValueError('CTS changed design identity or units')
    for field in ('DIEAREA','ROW','TRACKS'):
        if before.statements(field)!=after.statements(field):
            raise ValueError(f'CTS changed frozen {field}')
    for section in ('PINS','NONDEFAULTRULES','BLOCKAGES','REGIONS','GROUPS'):
        if before.section(section)!=after.section(section):
            raise ValueError(f'CTS changed frozen {section}')
    if not geometry_verified and power_routes(before)!=power_routes(after):
        raise ValueError('CTS changed frozen power geometry')
    old_vias=before.section('VIAS');new_vias=after.section('VIAS')
    frozen={v for section in ('SPECIALNETS','PINS') for r in before.section(section).values() for v in r if v in old_vias}
    if geometry_verified:
        frozen={v for r in before.section('PINS').values() for v in r if v in old_vias}
    if any(new_vias.get(v)!=old_vias[v] for v in frozen):
        raise ValueError('CTS changed frozen power or IO via')
    old,new=before.section('COMPONENTS'),after.section('COMPONENTS')
    if any(new.get(n)!=r for n,r in old.items()):
        raise ValueError('CTS changed frozen data cells or placement')
    if set(after.cells.values())-set(allowed_cells):
        raise ValueError('CTS cell outside fixed PDK')
    _, old_clocks, old_sinks=tree(before)
    buffers, clocks, sinks=tree(after)
    if buffers != set(new)-set(old) or sinks!=old_sinks:
        raise ValueError('CTS must add only clock cells and preserve every sink')
    data=lambda d,cn:{n:e for n,e in d.endpoints().items() if n not in cn}
    if data(before,old_clocks)!=data(after,clocks):
        raise ValueError('CTS changed data connectivity')
    for net,r in after.section('NETS').items():
        routed=any(w in ('ROUTED','FIXED','COVER','SHIELD','VIRTUAL') for w in r)
        if net in clocks:
            if not routed or 'VIRTUAL' in r:
                raise ValueError('CTS clock net has no complete physical route')
        elif routed:
            raise ValueError('CTS submission contains data routing')
    return clocks
