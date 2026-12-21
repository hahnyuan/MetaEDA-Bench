"""Analyze a mapped netlist without synthesis, optimization or retiming."""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import re
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from common import EvaluationError, digest, execute, write_json
from genus.run import parse_metrics, tcl_word
from netlist.structure import check_structure, library_cells, library_symbols
from pdk_config import load_pdk


NUMBER = r'[-+]?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?'


def parse_area(report, top):
    """report_area -summary: Instance Module Cell-Count Cell-Area Net-Area Total-Area."""
    rows = re.findall(rf'^\s*{re.escape(top)}\s+\S+\s+(\d+)\s+({NUMBER})\s+({NUMBER})\s+({NUMBER})(?:\s|$)', report, re.M)
    if len(rows) != 1:
        raise ValueError('Expected exactly one top-level Cell-Area row in report_area')
    count, area, _, _ = rows[0]
    area = float(area)
    if not math.isfinite(area) or area <= 0:
        raise ValueError('report_area must contain a finite positive Cell-Area')
    return int(count), area


def check_timing_intent(report):
    required = (
        'Unconnected/logic driven clocks',
        'Sequential clock pins without clock waveform',
        'Loop-breaking cells for combinational feedback',
        'Inputs without clocked external delays',
        'Outputs without clocked external delays',
        'Inputs without external driver/transition',
        'Outputs without external load',
    )
    if 'Lint summary' not in report:
        raise ValueError('Missing timing intent lint summary')
    body = report.split('Lint summary', 1)[1]
    totals = re.findall(r'^\s*Total:\s*(\d+)\s*$', body, re.M)
    if len(totals) != 1 or int(totals[0]) != 0:
        raise ValueError('Timing intent check has violations or missing lint summary')
    for label in required:
        values = re.findall(r'^\s*'+re.escape(label)+r'\s+(\d+)\s*$', body, re.M)
        if len(values) != 1 or int(values[0]) != 0:
            raise ValueError(f'Missing or violated timing intent category: {label}')


def run_analysis(netlist, pdk_config, sdc, output_dir, *, top, genus='genus', timeout=1800):
    netlist, pdk_config, sdc = [Path(p).resolve(strict=True) for p in (netlist, pdk_config, sdc)]
    raw = json.loads(pdk_config.read_text())
    if not isinstance(raw, dict):
        raise ValueError('PDK config must be an object')
    pdk = load_pdk(pdk_config, hold_corner=raw.get('setup_corner'))
    if not isinstance(top, str) or not re.fullmatch(r'[A-Za-z_][A-Za-z0-9_$]*', top):
        raise ValueError('Require an ordinary Verilog top identifier')
    if not math.isfinite(timeout) or timeout <= 0:
        raise ValueError('Timeout must be finite and positive')
    executable = shutil.which(genus)
    if executable is None:
        raise FileNotFoundError(f'Genus executable not found: {genus}')
    structure = check_structure(netlist.read_text(), library_cells(pdk['libraries']), top,
                                reserved_names=library_symbols(pdk_config.parent / p for p in pdk.get('verilog', [])))
    out = Path(output_dir).resolve()
    if out.exists() and any(out.iterdir()):
        raise ValueError(f'Output directory must be empty: {out}')
    for name in ('inputs', 'reports'):
        (out / name).mkdir(parents=True, exist_ok=True)
    for source, target in ((netlist, 'design.v'), (sdc, 'timing.sdc'), (pdk_config, 'pdk.json')):
        shutil.copyfile(source, out/'inputs'/target)
    shutil.copyfile(Path(__file__).parent/'templates/analyze.tcl', out/'analyze.tcl')
    libs = ' '.join(map(tcl_word, pdk['libraries']))
    corner = pdk['setup_corner']
    if pdk['analysis_views']:
        (out/'inputs/mmmc.tcl').write_text('\n'.join([
            f'create_library_set -name LIB -timing [list {libs}]',
            'create_timing_condition -name TC -library_sets LIB',
            'create_rc_corner -name RC',
            'create_delay_corner -name DC -timing_condition TC -rc_corner RC',
            'create_constraint_mode -name FUNC -sdc_files inputs/timing.sdc',
            f'create_analysis_view -name {corner} -constraint_mode FUNC -delay_corner DC',
            f'set_analysis_view -setup {corner} -hold {corner}', '',
        ]))
    (out/'run.tcl').write_text('\n'.join([
        f'set top {tcl_word(top)}', f'set use_mmmc {int(bool(pdk["analysis_views"]))}',
        f'set libraries [list {libs}]', 'source analyze.tcl', '',
    ]))
    config = dict(method='genus_netlist_analysis', top=top, setup_corner=corner,
                  optimize=False, retime=False, timeout=timeout, genus=executable,
                  structure=structure, pdk=pdk,
                  inputs_sha256={name: digest(out/'inputs'/name) for name in ('design.v','timing.sdc','pdk.json')},
                  libraries_sha256={p: digest(p) for p in pdk['libraries']},
                  template_sha256=digest(out/'analyze.tcl'))
    write_json(out/'run_config.json', config)
    summary = dict(status='failed', method='genus_netlist_analysis', top=top,
                   optimize=False, retime=False, timing_corner=corner,
                   config='run_config.json', area_source='report_area.Cell-Area')
    reports = ('design', 'timing_intent', 'timing', 'area', 'qor', 'gates')
    try:
        summary['elapsed_seconds'] = execute([executable, '-no_gui', '-batch', '-files', 'run.tcl'],
                                            out/'genus.log', timeout, cwd=out)
        for path in [out/'complete', *(out/'reports'/f'{name}.rpt' for name in reports)]:
            if not path.is_file() or not path.stat().st_size:
                raise ValueError(f'Missing analysis artifact: {path.name}')
        check_timing_intent((out/'reports/timing_intent.rpt').read_text())
        metrics = parse_metrics((out/'reports/qor.rpt').read_text(), (out/'reports/timing.rpt').read_text())
        metrics['cell_count'], metrics['area'] = parse_area((out/'reports/area.rpt').read_text(), top)
        for key in ('worst_slack', 'critical_path_data_delay'):
            if metrics[key] is None or not math.isfinite(metrics[key]):
                raise ValueError(f'Missing finite timing metric: {key}')
        if metrics['time_unit'] is None:
            raise ValueError('Missing timing unit')
        if digest(netlist) != config['inputs_sha256']['design.v']:
            raise ValueError('Input netlist changed during analysis')
        summary.update(status='success', metrics=metrics,
                       reports={name: f'reports/{name}.rpt' for name in reports})
    except (EvaluationError, OSError, ValueError) as exc:
        summary['error'] = str(exc)
    write_json(out/'summary.json', summary)
    if summary['status'] != 'success':
        raise RuntimeError(f"{summary['error']}; see {out}")
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('netlist', 'pdk-config', 'sdc', 'output-dir'):
        parser.add_argument('--'+name, required=True, type=Path)
    parser.add_argument('--top', required=True)
    parser.add_argument('--genus', default='genus')
    parser.add_argument('--timeout', type=float, default=1800)
    args = parser.parse_args()
    try:
        result = run_analysis(args.netlist, args.pdk_config, args.sdc, args.output_dir,
                              top=args.top, genus=args.genus, timeout=args.timeout)
    except (OSError, ValueError, RuntimeError) as exc:
        parser.exit(1, f'Error: {exc}\n')
    print(json.dumps(result, indent=2))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
