"""Validate and score a fixed-contract standard-cell netlist submission."""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import EvaluationError, ROOT, digest, load_config, new_run, write_json
from generators import TASKS
import generators
from genus.analyze import run_analysis
from netlist.structure import check_structure, library_cells, library_symbols
from pdk_config import load_pdk
from questasim.hdl import simulate_hdl


def context(task, pdk, analysis_template):
    """Paths are excluded so a frozen baseline can move between workspaces."""
    return dict(
        assets={a.name:digest(a) for a in sorted((task/'assets').glob('*.mem'))},
        structure_sha256=digest(ROOT/'eval/netlist/structure.py'),
        timing_sha256=digest(task/'timing.sdc'), testbench_sha256=digest(task/'testbench.v'),
        template_sha256=digest(analysis_template), timing_corner=pdk['setup_corner'],
        libraries_sha256=sorted(digest(p) for p in pdk['libraries']),
        cell_models_sha256=sorted(digest(p) for p in pdk['verilog']),
        verification_sha256={str(p.relative_to(ROOT/'eval')): digest(p) for p in [
            ROOT/'eval/generators.py',
            ROOT/'eval/questasim/hdl.py', ROOT/'eval/questasim/range_golden.py']},
    )


def score(area, reference_area):
    for value in (area, reference_area):
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value) or value <= 0:
            raise ValueError('Area must be finite and positive')
    return reference_area / area


def evaluate(task_name, candidate, output=None, *, reference=False, verification_mode=None,
             stimulus=None, golden=None):
    if task_name not in TASKS:
        raise ValueError('Unknown synthesis task')
    task = ROOT/'benchmark/synthesis'/task_name
    out = new_run(output, base=ROOT/'data/synthesis'/task_name/'runs')
    print(f'RUN_DIR={out}', flush=True)
    summary = dict(status='failed', task=task_name, mode='reference' if reference else 'candidate',
                   source_check='not_run', simulation='not_run', analysis='not_run',
                   setup_budget='not_run', score=None, area_source='report_area.Cell-Area')
    try:
        source = task/'reference.v' if reference else Path(candidate).resolve(strict=True)
        snapshot = out/'candidate.v'; shutil.copyfile(source, snapshot)
        summary['candidate_sha256'] = digest(snapshot)
        manifest = json.loads((task/'reference.json').read_text())
        # Pin the shared PDK config; an arbitrary candidate-selected PDK is not a scoring input.
        config_path = ROOT/'env/asap7.json'
        raw = json.loads(config_path.read_text())
        pdk = load_pdk(config_path, hold_corner=raw['setup_corner'])
        template = ROOT/'eval/genus/templates/analyze.tcl'
        summary['context'] = context(task, pdk, template)
        if reference and summary['candidate_sha256'] != manifest['reference_sha256']:
            raise ValueError('Reference netlist differs from its frozen source manifest')
        if not reference:
            baseline = manifest.get('validation')
            if not baseline or baseline.get('status') != 'pass':
                raise ValueError('Reference must be validated before scoring candidates')
            if baseline['context'] != summary['context']:
                raise ValueError('Scoring context differs from the validated reference; revalidate baseline')
        summary['source_check'] = 'failed'
        summary['structure'] = check_structure(snapshot.read_text(), library_cells(pdk['libraries']), task_name.replace('-', '_'),
                                               reserved_names=library_symbols(pdk['verilog']))
        summary['source_check'] = 'pass'
        tb = out/'testbench.v'; shutil.copyfile(task/'testbench.v', tb)
        sdc = out/'timing.sdc'; shutil.copyfile(task/'timing.sdc', sdc)
        prepared = generators.generate(task_name, out/'generated', verification_mode=verification_mode,
                                        stimulus=stimulus, golden=golden)
        libraries = [*pdk['verilog'], *generators.libraries(task_name)]
        summary['simulation'] = 'failed'
        summary['simulation'] = simulate_hdl(
            [snapshot, tb, *prepared.pop('sources')], out/'sim', load_config(resolve_pdk=False),
            top='testbench', libraries=libraries, standard_cells=True, **prepared)
        summary['analysis'] = 'failed'
        analysis = run_analysis(snapshot, config_path, sdc, out/'analysis', top=task_name.replace('-', '_'))
        summary['analysis'] = analysis
        summary['setup_budget'] = 'failed'
        if analysis['metrics']['worst_slack'] < 0:
            raise ValueError('Submitted netlist violates the setup timing budget')
        summary['setup_budget'] = 'pass'
        import re
        log = (out/'analysis/reports/area.rpt').read_text()
        version = re.search(r'Genus\(TM\) Synthesis Solution\s+(\S+)', log)
        if not version:
            raise ValueError('Cannot identify Genus version')
        summary['genus_version'] = version[1]
        if not reference and summary['genus_version'] != baseline['genus_version']:
            raise ValueError('Genus version differs from the validated reference')
        area = analysis['metrics']['area']
        summary['area'] = area
        summary['score'] = score(area, area if reference else baseline['area'])
        summary['status'] = 'pass'
    except (EvaluationError, OSError, ValueError, RuntimeError, KeyError) as exc:
        summary['error'] = str(exc)
        print(f'FAIL: {exc}', file=sys.stderr)
    write_json(out/'summary.json', summary)
    print(f"STATUS={summary['status'].upper()}", flush=True)
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--task', choices=sorted(TASKS), required=True)
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument('--candidate', type=Path)
    selection.add_argument('--reference', action='store_true', help='Maintainer baseline self-test')
    parser.add_argument('--output', type=Path)
    parser.add_argument('--verification-mode', choices=('compare', 'golden', 'range-golden'))
    parser.add_argument('--stimulus', type=Path)
    parser.add_argument('--golden', type=Path)
    args = parser.parse_args()
    candidate = args.candidate or ROOT/'benchmark/synthesis'/args.task/'solution.v'
    summary = evaluate(args.task, candidate, args.output, reference=args.reference,
                       verification_mode=args.verification_mode, stimulus=args.stimulus, golden=args.golden)
    return 0 if summary['status'] == 'pass' else 1


if __name__ == '__main__':
    raise SystemExit(main())
