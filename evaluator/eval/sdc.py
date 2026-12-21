"""Read explicitly declared SDC units before configuring a tool reader."""
import re


def sdc_units(source):
    """Innovus ignores SDC set_units; configure its reader before init_design."""
    units = {}
    for command in re.findall(r'(?m)^\s*set_units\s+([^;\n]+)', source.replace('\\\n', ' ')):
        for kind, raw in re.findall(r'-(time|capacitance)\s+([^\s]+)', command.split('#')[0]):
            unit = raw.strip('{}"').lower()
            if unit in ('ps', 'ns', 'ff', 'pf'):
                unit = '1'+unit
            allowed = ('1ps', '10ps', '100ps', '1ns') if kind == 'time' else ('1ff', '1pf')
            if unit not in allowed:
                raise ValueError(f'Unsupported SDC {kind} unit: {raw}')
            if kind in units and units[kind] != unit:
                raise ValueError(f'Conflicting SDC {kind} units')
            units[kind] = unit
    if set(units) != {'time', 'capacitance'}:
        raise ValueError('SDC must explicitly declare set_units -time and -capacitance')
    return units

