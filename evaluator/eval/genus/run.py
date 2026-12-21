"""Run isolated Genus synthesis; paths in PDK JSON are relative to that JSON."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from sdc import sdc_units
from pdk_config import load_pdk


def tcl_word(value: str) -> str:
    """Quote a Tcl word without allowing substitution of input paths or defines."""
    return '"' + ''.join('\\' + c if c in '\\"$[]' else
                         '\\n' if c == '\n' else '\\r' if c == '\r' else c
                         for c in value) + '"'


def parse_metrics(qor: str, timing: str) -> dict:
    """Extract Genus report values without assuming Liberty time/area units."""
    number = r"[-+]?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?"
    def value(pattern: str):
        match = re.search(pattern, qor, re.MULTILINE)
        return float(match[1]) if match else None
    # MMMC omits a repeated view name on subsequent, indented cost-group rows.
    groups = re.findall(rf"^[ \t]*\S+[ \t]+(?:\S+[ \t]+)?({number})[ \t]+({number})[ \t]+\d+[ \t]*$",
                        qor, re.MULTILINE)
    unit = re.search(r"Path 1: .*?\([-+\d.]+ (\w+)\)", timing)
    delay = re.search(rf"Data Path:-\s+({number})", timing)
    count = value(r"^Leaf Instance Count\s+(\d+)")
    return {
        'cell_count': int(count) if count is not None else None,
        'area': value(rf"^Cell Area\s+({number})"),
        'worst_slack': min(float(g[0]) for g in groups) if groups else None,
        'tns': value(rf"^Total\s+({number})\s+\d+\s*$"),
        'critical_path_data_delay': float(delay[1]) if delay else None,
        'time_unit': unit[1] if unit else None,
        'area_unit': 'library area units',
    }


def run_synthesis(netlist: str | Path, pdk_config: str | Path,
                  sdc: str | Path, output_dir: str | Path, *, top: str,
                  defines: list[str] | None = None, genus: str = 'genus',
                  timeout: float = 1800, retime: bool = True,
                  protect_modules: list[str] | None = None, setup_corner: str | None = None,
                  hold_corner: str | None = None) -> dict:
    """Synthesize HDL (including structural Verilog) into a new/empty directory.

    Returns summary on success; raises RuntimeError on tool failure after saving
    summary.json. Invalid inputs raise ValueError/FileNotFoundError before launch.
    SDC must declare its units (e.g. set_units -time ns).
    Retiming defaults on. protect_modules selects elaborated module names/patterns
    whose register boundaries must remain fixed; each pattern must match.
    """
    protect_modules = list(protect_modules or [])
    if not isinstance(retime, bool):
        raise ValueError('retime must be a boolean')
    if any(not isinstance(name, str) or not name.strip() for name in protect_modules):
        raise ValueError('protect_modules must contain nonempty module patterns')
    if protect_modules and not retime:
        raise ValueError('protect_modules requires retime=true')
    netlist, pdk_config, sdc = (Path(p).resolve(strict=True)
                              for p in (netlist, pdk_config, sdc))
    pdk = load_pdk(pdk_config, setup_corner=setup_corner, hold_corner=hold_corner)
    views = pdk['analysis_views']
    setup_corner, hold_corner = pdk['setup_corner'], pdk['hold_corner']
    libraries = pdk['libraries']
    if not top or timeout <= 0:
        raise ValueError('top must be nonempty and timeout must be positive')
    executable = shutil.which(genus)
    if executable is None:
        raise FileNotFoundError(f'Genus executable not found: {genus}')
    out = Path(output_dir).resolve()
    if out.exists() and any(out.iterdir()):
        raise ValueError(f'Output directory must be empty: {out}')
    out.mkdir(parents=True, exist_ok=True)
    for name in ('inputs', 'outputs', 'reports'):
        (out / name).mkdir()
    shutil.copy2(netlist, out / 'inputs/design.v')
    shutil.copy2(sdc, out / 'inputs/timing.sdc')
    shutil.copy2(pdk_config, out / 'inputs/pdk.json')
    shutil.copy2(Path(__file__).parent / 'templates/synth.tcl', out / 'synth.tcl')
    config = dict(top=top, netlist=str(netlist), sdc=str(sdc),
                  pdk_config=str(pdk_config), pdk=pdk, libraries=libraries,
                  defines=list(defines or []), genus=executable, timeout=timeout,
                  retime=retime, protect_modules=protect_modules, analysis_views=views)
    (out / 'run_config.json').write_text(json.dumps(config, indent=2) + '\n')
    if views:
        mmmc = []
        for name, view in views.items():
            libs = ' '.join(map(tcl_word, view['liberty']))
            mmmc += [f'create_library_set -name {name} -timing [list {libs}]',
                     f'create_timing_condition -name TC_{name} -library_sets {name}',
                     f'create_rc_corner -name RC_{name}',
                     f'create_delay_corner -name DC_{name} -timing_condition TC_{name} -rc_corner RC_{name}']
        mmmc += ['create_constraint_mode -name FUNC -sdc_files inputs/timing.sdc']
        mmmc += [f'create_analysis_view -name {c} -constraint_mode FUNC -delay_corner DC_{c}' for c in views]
        mmmc += [f'set_analysis_view -setup {setup_corner} -hold {hold_corner}']
        (out / 'inputs/mmmc.tcl').write_text('\n'.join(mmmc) + '\n')
    script = '\n'.join([
        f'set top {tcl_word(top)}',
        f'set use_mmmc {int(bool(views))}',
        f"set setup_view {tcl_word(setup_corner or '')}",
        'set libraries [list ' + ' '.join(map(tcl_word, libraries)) + ']',
        'set defines [list ' + ' '.join(map(tcl_word, config['defines'])) + ']',
        f'set retime {int(retime)}',
        'set protect_modules [list ' + ' '.join(map(tcl_word, protect_modules)) + ']',
        'set netlist inputs/design.v', 'set sdc inputs/timing.sdc',
        'source synth.tcl', '',
    ])
    (out / 'run.tcl').write_text(script)
    command = [executable, '-no_gui', '-batch', '-files', 'run.tcl']
    summary = dict(schema_version=1, tool='genus', top=top, status='failed',
                   retime=retime, protect_modules=protect_modules,
                   command=command, returncode=None,
                   artifacts={'netlist': 'outputs/mapped.v',
                              'sdc': 'outputs/mapped.sdc',
                              'config': 'run_config.json', 'log': 'genus.log',
                              'reports': {k: f'reports/{k}.rpt'
                                          for k in ('timing', 'area', 'gates', 'qor')}},
                   units={'timing': 'see timing.rpt header',
                          'area': 'library area units; see PDK config'})
    if views:
        summary['analysis_views'] = {'setup': [setup_corner], 'hold': [hold_corner],
                                     'hold_analysis': 'export_only_in_genus'}
        summary['artifacts'].update(mmmc='outputs/mmmc.tcl',
                                    mode_sdcs={'FUNC': 'outputs/FUNC.sdc'},
                                    innovus_init='outputs/innovus_init.tcl',
                                    handoff='outputs/handoff.json')
        summary['artifacts']['reports']['analysis_views'] = 'reports/analysis_views.rpt'
    started = time.monotonic()
    try:
        with (out / 'genus.log').open('w') as log:
            result = subprocess.run(command, cwd=out, stdout=log,
                                    stderr=subprocess.STDOUT, timeout=timeout, check=False)
        summary['returncode'] = result.returncode
        required = ['complete', 'outputs/mapped.v', 'outputs/mapped.sdc'] + [
            f'reports/{k}.rpt' for k in ('timing', 'area', 'gates', 'qor')]
        if views:
            required += ['outputs/mmmc.tcl', 'outputs/FUNC.sdc', 'reports/analysis_views.rpt']
        missing = [p for p in required if not (out / p).is_file() or (out / p).stat().st_size == 0]
        if result.returncode or missing:
            raise RuntimeError(f'Genus exit={result.returncode}; missing artifacts={missing}')
        summary['metrics'] = parse_metrics((out / 'reports/qor.rpt').read_text(),
                                           (out / 'reports/timing.rpt').read_text())
        if views:
            handoff = out / 'outputs'
            units = sdc_units((handoff / 'FUNC.sdc').read_text())
            lefs = ' '.join(map(tcl_word, views[setup_corner]['lef']))
            (handoff / 'innovus_init.tcl').write_text('\n'.join([
                '# Source this file in Innovus legacy UI, then continue physical implementation.',
                'set handoff_dir [file dirname [file normalize [info script]]]',
                f'set init_top_cell {tcl_word(top)}',
                f'set init_lef_file [list {lefs}]',
                'set init_verilog [file join $handoff_dir mapped.v]',
                'set init_mmmc_file [file join $handoff_dir mmmc.tcl]',
                'set init_mmmc_version 2',
                'set init_pwr_net VDD', 'set init_gnd_net VSS',
                f"setLibraryUnit -time {units['time']} -cap {units['capacitance']}",
                'set handoff_previous_dir [pwd]',
                'try {', '    cd $handoff_dir', '    init_design',
                '    update_constraint_mode -name FUNC -sdc_files [list [file join $handoff_dir FUNC.sdc]]',
                '} finally {', '    cd $handoff_previous_dir', '}', '',
            ]))
            files = {p.name: hashlib.sha256(p.read_bytes()).hexdigest()
                     for p in handoff.iterdir() if p.is_file()}
            manifest = {'top': top, 'views': views, 'files_sha256': files, 'sdc_units': units,
                        'setup_views': [setup_corner], 'hold_views': [hold_corner],
                        'external_files_sha256': {name: hashlib.sha256(Path(name).read_bytes()).hexdigest()
                            for name in sorted({*views[setup_corner]['liberty'], *views[hold_corner]['liberty'], *views[setup_corner]['lef']})}}
            (handoff / 'handoff.json').write_text(json.dumps(manifest, indent=2) + '\n')
        summary['status'] = 'success'
    except (OSError, ValueError, subprocess.TimeoutExpired, RuntimeError) as exc:
        summary['error'] = str(exc)
    finally:
        summary['elapsed_seconds'] = round(time.monotonic() - started, 3)
        (out / 'summary.json').write_text(json.dumps(summary, indent=2) + '\n')
    if summary['status'] != 'success':
        raise RuntimeError(f"{summary['error']}; see {out / 'genus.log'}")
    return summary


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--netlist', required=True, type=Path)
    parser.add_argument('--pdk-config', required=True, type=Path)
    parser.add_argument('--sdc', required=True, type=Path)
    parser.add_argument('--output-dir', required=True, type=Path)
    parser.add_argument('--top', required=True)
    parser.add_argument('--define', action='append', default=[])
    parser.add_argument('--genus', default='genus')
    parser.add_argument('--timeout', type=float, default=1800)
    parser.add_argument('--retime', action=argparse.BooleanOptionalAction, default=True,
                        help='Enable register retiming (default: enabled)')
    parser.add_argument('--protect-module', action='append', default=[],
                        help='Keep a matching elaborated module boundary fixed; repeatable, requires retiming')
    parser.add_argument('--setup-corner', help='Override PDK setup_corner selection')
    parser.add_argument('--hold-corner', help='Override PDK hold_corner selection')
    args = parser.parse_args()
    try:
        summary = run_synthesis(args.netlist, args.pdk_config, args.sdc, args.output_dir,
                                top=args.top, defines=args.define,
                                genus=args.genus, timeout=args.timeout, setup_corner=args.setup_corner,
                                retime=args.retime, protect_modules=args.protect_module,
                                hold_corner=args.hold_corner)
    except (ValueError, OSError, RuntimeError) as exc:
        parser.exit(1, f'Error: {exc}\n')
    print(json.dumps(summary, indent=2))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
