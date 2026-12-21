"""Evaluate an independently produced standard DEF against a frozen task."""
import argparse
import json
import re
from pathlib import Path
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from common import ROOT, EvaluationError, digest, load_config, new_run, write_json
from physical.def_file import Def, physical_invariants, routing_layers, placement_pins, power_routes
from physical.eco import check_eco
from physical.metrics import read_metrics, placement_legal
from netlist.structure import library_cells
from pdk_config import load_pdk
from questasim.hdl import simulate_hdl
import generators

from innovus import stages as environment
from physical.catalog import metadata
from physical.native import import_diagnostics, frozen_geometry
from physical.scoring import denominators, score as geometry_score
from physical.clock_tree import check_cts
from physical.cts_metrics import check_entry, clock_quality, clock_latency, check_clock_snapshot


def context(task):
    info = metadata(task)
    stages = (('syn', 'place', 'cts', 'route', 'common', 'mmmc', 'export')
              if info['kind'] == 'placement' else ('common', 'extract', 'analyze', 'export'))
    if info['kind'] == 'cts':
        stages = ('common', 'extract', 'cts_input', 'cts_import', 'cts_latency', 'cts_handoff', 'cts_snapshot', 'route', 'clock_final', 'clock_quality', 'export')
    stages = (*stages, 'connectivity')
    if info['kind'] in ('cts', 'routing'):
        stages = (*stages, 'input', 'import_geometry')
    files = [*((ROOT/'eval/genus/templates/physical_syn.tcl' if name == 'syn' else ROOT/'eval/innovus/templates'/f'{name}.tcl') for name in stages),
             *(ROOT/'eval/physical'/f'{name}.py' for name in ('def_file', 'eco', 'metrics')),
             ROOT/'eval/physical/evaluate.py', ROOT/'eval'/('eval_'+info['kind'].replace('-', '_')+'.py'), ROOT/'eval/physical/catalog.py', ROOT/'eval/innovus/stages.py', ROOT/'env/asap7.json']
    files += [ROOT/'eval/physical/scoring.py']
    if info['kind'] in ('cts', 'routing'):
        files += [ROOT/'eval/physical/native.py', ROOT/'eval/physical/clock_tree.py']
    if info['kind'] == 'cts':
        files += [ROOT/'eval/physical/cts_metrics.py']
    files += [task/'input.def', task/'design.v', task/'timing.sdc', task/'testbench.v',
              *sorted((task/'constraints').glob('*')), *sorted((task/'assets').glob('*.mem')),
              ROOT/'eval/generators.py',
              ROOT/'eval/questasim/hdl.py', ROOT/'eval/questasim/range_golden.py']
    return {str(p.relative_to(ROOT)): digest(p) for p in files}


def simulate(task, netlist, out, **verification):
    task_name = metadata(task)["design"]
    config = load_config(resolve_pdk=False)
    pdk = load_pdk(ROOT/'env/asap7.json')
    prepared = generators.generate(task_name, out/'generated', **verification)
    return simulate_hdl([netlist, task/'testbench.v',
                         *prepared.pop('sources')], out/'sim', config, top='testbench',
                        libraries=[*pdk['verilog'], *generators.libraries(task_name)],
                        standard_cells=True, **prepared)


def import_stage(out, name, result, key):
    try:
        environment.stage(out, name)
    finally:
        diagnostics = result[key] = import_diagnostics(out/name)
        errors = sum(d['count'] for d in diagnostics['diagnostics'] if d['severity'] == 'ERROR')
        print(f"IMPORT_DIAGNOSTICS stage={name} errors={errors} "
              f"codes={','.join(diagnostics['errors'] + diagnostics['warnings'])} "
              f"discarded_geometry={diagnostics['discarded_geometry']} log={diagnostics['log']}", flush=True)


def evaluate(task, candidate=None, *, reference=False, output=None, **verification):
    task = Path(task).resolve(strict=True)
    info = metadata(task)
    out = new_run(output, base=ROOT/'data'/info['kind']/task.name/'runs')
    print(f'RUN_DIR={out}', flush=True)
    result = dict(status='failed', score=0, task=task.name, kind=info['kind'], context=context(task))
    try:
        manifest = json.loads((task/'reference.json').read_text())
        baseline = manifest['validation']
        if not reference and (baseline.get('status') != 'pass' or baseline['context'] != result['context']):
            raise ValueError('Reference is unvalidated or its evaluation context changed')
        source = task/'reference.def' if reference else Path(candidate).resolve(strict=True)
        snapshot = out/'candidate.def'; shutil.copyfile(source, snapshot)
        result['candidate_sha256'] = digest(snapshot)
        if reference and manifest.get('reference_sha256') != result['candidate_sha256']:
            raise ValueError('Reference DEF differs from its source manifest; repackage explicitly')
        before = Def.read(task/'input.def')
        kind = info['kind']
        continuous = kind in ('cts', 'routing')
        assets = task
        pdk = load_pdk(ROOT/'env/asap7.json')
        if continuous:
            sizes = denominators(before)
            environment.prepare(out, netlist=assets/'design.v', sdc=assets/'timing.sdc',
                                top=info['design'].replace('-', '_'), candidate=snapshot,
                                constraints=assets/'constraints/mmmc.tcl', mode=kind,
                                frozen_input=task/'input.def')
            import_stage(out, 'input', result, 'native_input')
            import_stage(out, 'extract', result, 'native_candidate')
            before = Def.read(out/'input/input.def')
            after = Def.read(out/'extract/extract.def')
            frozen_geometry(out/'input/import_geometry.tsv', out/'extract/import_geometry.tsv', before, kind)
            with (out/'config.tcl').open('a') as config:
                config.write('set candidate '+environment.quote(out/'extract/extract.def')+'\n')
            result['normalized_sha256'] = digest(out/'extract/extract.def')
        else:
            after = Def.read(snapshot)
        if before.design != after.design or before.units != after.units:
            raise ValueError('Design name or DEF units changed')
        routing_layers(after)
        if kind == 'cts':
            clocks = check_cts(before, after, library_cells(pdk['libraries']), geometry_verified=True)
        elif kind != 'placement':
            physical_invariants(before, after, kind, geometry_verified=continuous)
            check_eco(before, after, library_cells(pdk['libraries']))
        elif before.cells != after.cells or before.endpoints() != after.endpoints():
            raise ValueError('Placement changed logical cells or connectivity')
        else:
            placement_pins(before, after)
            if any(word in ('ROUTED', 'FIXED', 'COVER', 'NEW', 'SHIELD')
                   for record in after.section('NETS').values() for word in record):
                raise ValueError('Placement submission must not contain signal routing')
        for inst, record in after.section('COMPONENTS').items():
            if 'PLACED' not in record and 'FIXED' not in record:
                raise ValueError(f'Unplaced component: {inst}')
        for pin, record in after.section('PINS').items():
            if 'PLACED' not in record and 'FIXED' not in record:
                raise ValueError(f'Unplaced I/O pin: {pin}')
        if not continuous:
            environment.prepare(out, netlist=assets/'design.v', sdc=assets/'timing.sdc',
                                top=info['design'].replace('-', '_'), candidate=snapshot,
                                constraints=assets/'constraints/mmmc.tcl',
                                mode='placement' if kind == 'placement' else 'analysis',
                                core=after.core if kind == 'placement' else ())
        result['pdk'] = json.loads((out/'manifest.json').read_text())['pdk']
        if not reference and result['pdk'] != baseline['pdk']:
            raise ValueError('PDK contents differ from validated reference')
        if kind == 'placement':
            environment.stage(out, 'syn')
            environment.stage(out, 'place')
            if not placement_legal(out/'place/placement.rpt'):
                raise ValueError('Submitted placement is illegal before CTS')
            skeleton = Def.read(out/'place/input.def')
            # Only cells/pins may differ from the environment-generated skeleton.
            for key in ('DIEAREA', 'ROW', 'TRACKS'):
                if skeleton.statements(key) != after.statements(key):
                    raise ValueError(f'Placement changed canonical {key}')
            if power_routes(skeleton) != power_routes(after):
                raise ValueError('Placement changed environment SPECIALNETS')
            for key in ('VIAS', 'NONDEFAULTRULES', 'BLOCKAGES', 'REGIONS', 'GROUPS'):
                if skeleton.section(key) != after.section(key):
                    raise ValueError(f'Placement changed environment {key}')
            environment.stage(out, 'cts'); environment.stage(out, 'route')
            physical = out/'route'
            netlist = physical/'route.v'
        elif kind == 'cts':
            (out/'clock_nets.tcl').write_text('set cts_clock_nets [list '+ ' '.join(environment.quote(n) for n in sorted(clocks))+']\n')
            environment.stage(out, 'cts_input')
            result['cts_entry'] = check_entry(out/'cts_input')
            environment.stage(out, 'cts_latency')
            result['clock_latency'] = clock_latency(out/'cts_latency')
            check_clock_snapshot(out/'cts_input/cts_input.def', out/'cts_latency/cts_latency.def')
            environment.stage(out, 'cts_handoff')
            check_clock_snapshot(out/'cts_input/cts_input.def', out/'cts_handoff/cts_handoff.def')
            environment.stage(out, 'route')
            environment.stage(out, 'clock_final')
            result['clock_quality'] = clock_quality(out/'clock_final')
            physical = out/'route'
            netlist = physical/'route.v'
        else:
            if not continuous:
                environment.stage(out, 'extract')
            environment.stage(out, 'analyze')
            physical = out/'analyze'
            netlist = physical/'analyze.v'
        log = (physical/('opt-console.log' if kind in ('placement', 'cts') else 'analyze-console.log')).read_text()
        result['innovus_version'] = re.search(r'Version:\s*v([0-9][\w.-]+)', log)[1]
        if result['innovus_version'] != '23.14-s088_1':
            raise ValueError('Physical benchmarks require Innovus 23.14-s088_1')
        result['simulation'] = simulate(task, netlist, out, **verification)
        result['metrics'] = read_metrics(physical, continuous=continuous)
        if not result['metrics']['pass_physical']:
            raise ValueError('Timing, geometric DRC or connectivity acceptance failed')
        result['core_area'] = after.core[0]*after.core[1]
        if result['core_area'] <= 0:
            raise ValueError('Core area must be positive')
        result['score'] = (1.0 if reference else baseline['core_area']/result['core_area']) if kind == 'placement' else 1
        if continuous:
            scoring = geometry_score(kind, sizes, result['metrics']['drc'],
                                     result.get('cts_entry', {}).get('clock_drc'))
            result['scoring'] = scoring
            result['drc_clean'] = scoring['drc_clean']
            if reference and not scoring['drc_clean']:
                raise ValueError('Reference must have zero DRC at every scored stage')
            result['score'] = scoring['score']
        result['status'] = 'pass'
    except (EvaluationError, OSError, ValueError, RuntimeError, KeyError) as exc:
        result['score'] = 0
        result['error'] = str(exc)
        print(f'FAIL: {exc}', file=sys.stderr)
    write_json(out/'summary.json', result)
    print(f"STATUS={result['status'].upper()}", flush=True)
    return result


def main(kind):
    from physical.catalog import tasks
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--task', choices=tasks(kind), required=True)
    selection = ap.add_mutually_exclusive_group()
    selection.add_argument('--reference', action='store_true')
    selection.add_argument('--candidate', type=Path)
    ap.add_argument('--output', type=Path)
    ap.add_argument('--verification-mode', choices=('compare', 'golden', 'range-golden'))
    ap.add_argument('--stimulus', type=Path)
    ap.add_argument('--golden', type=Path)
    args = ap.parse_args()
    task = ROOT/'benchmark'/kind/args.task
    r = evaluate(task, args.candidate or task/'solution.def', reference=args.reference, output=args.output,
                 verification_mode=args.verification_mode, stimulus=args.stimulus, golden=args.golden)
    return 0 if r['status'] == 'pass' else 1
