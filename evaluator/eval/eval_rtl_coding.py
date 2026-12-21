"""Development runner for self-contained RTL coding tasks."""
from __future__ import annotations

import argparse
import importlib.util
import json
import math
from pathlib import Path
import re
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import EvaluationError, ROOT, digest, load_config, new_run, write_json
from genus.run import run_synthesis
from pdk_config import load_pdk
from questasim.hdl import simulate_hdl
import generators


def check_source(source):
    """Conservative single-file policy; no external IP or preprocessing aliases.

    Comments are ignored. Macros/includes and simulation system tasks are not
    permitted in this initial track, so they cannot hide an IP instantiation or
    manufacture the TB's completion record. This is not an HDL security sandbox.
    """
    text = re.sub(r'//[^\n]*|/\*.*?\*/', ' ', source, flags=re.S)
    text = re.sub(r'^\s*`(?:timescale|default_nettype)\b[^\n]*', '', text, flags=re.M)
    if '`' in text:
        raise EvaluationError('Candidate must not use macros, includes or conditional compilation', 'invalid')
    if re.search(r'\b(?:DW\w*|CW\w*)\b', text):
        raise EvaluationError('Candidate must not instantiate DesignWare/ChipWare IP', 'invalid')
    if re.search(r'\$(?!signed\b|unsigned\b|clog2\b)', text):
        raise EvaluationError('Candidate must not use simulation system tasks', 'invalid')


def check_timing(summary):
    metrics = summary.get('metrics', {})
    for key in ('worst_slack', 'critical_path_data_delay'):
        value = metrics.get(key)
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
            raise EvaluationError(f'Missing or invalid timing metric: {key}', 'invalid')
    if summary.get('status') != 'success' or metrics['worst_slack'] < 0:
        raise EvaluationError('Synthesis or timing budget failed', 'invalid')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--candidate', required=True, type=Path)
    parser.add_argument('--top', required=True)
    parser.add_argument('--testbench', required=True, type=Path)
    generation = parser.add_mutually_exclusive_group()
    generation.add_argument('--task', choices=generators.TASK_NAMES,
                            help='Registered verification contract in eval/')
    generation.add_argument('--generate', type=Path,
                            help='External Python module exporting generate(out, **verification)')
    parser.add_argument('--tb-top', default='testbench')
    parser.add_argument('--library', action='append', default=[], type=Path)
    parser.add_argument('--verification-mode', choices=('golden', 'compare', 'range-golden'))
    parser.add_argument('--stimulus', type=Path)
    parser.add_argument('--golden', type=Path)
    parser.add_argument('--sdc', required=True, type=Path)
    parser.add_argument('--pdk-config', type=Path, default=ROOT / 'env/asap7.json')
    parser.add_argument('--reference', action='store_true', help='Reference self-test; exempt from candidate IP policy')
    parser.add_argument('--retime', action=argparse.BooleanOptionalAction, default=True)
    parser.add_argument('--protect-module', action='append', default=[])
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    out = new_run(args.output, base=ROOT / 'data/rtl-coding' / args.top / 'runs')
    summary = {'status': 'failed', 'mode': 'reference' if args.reference else 'candidate',
               'source_check': 'exempt' if args.reference else 'pending',
               'simulation': 'not_run', 'synthesis': 'not_run', 'setup_budget': 'not_run'}
    print(f'RUN_DIR={out}', flush=True)
    try:
        pdk_config = json.loads(args.pdk_config.read_text())
        if not isinstance(pdk_config, dict):
            raise ValueError('PDK config must be an object')
        corner = pdk_config.get('setup_corner')
        # The generic Genus handoff has setup/hold roles. Bind both to the
        # selected setup corner so this track never needs a second library.
        load_pdk(args.pdk_config, hold_corner=corner)
        summary['timing_corner'] = corner
        summary['timing_method'] = 'genus_setup'
        candidate = out / 'candidate.v'
        shutil.copyfile(args.candidate, candidate)
        summary['candidate_sha256'] = digest(candidate)
        if not args.reference:
            summary['source_check'] = 'failed'
            check_source(candidate.read_text())
            summary['source_check'] = 'pass'
        summary['simulation'] = 'failed'
        tb = out / 'testbench.v'
        shutil.copyfile(args.testbench, tb)
        if (args.testbench.parent/'assets').is_dir():
            shutil.copytree(args.testbench.parent/'assets', out/'assets')
        simulation = dict(verification_mode=args.verification_mode,
                          stimulus=args.stimulus, golden=args.golden)
        sources = [candidate, tb]
        libraries = list(args.library)
        if args.task is not None:
            if args.top != args.task.replace('-', '_'):
                raise ValueError('--top does not match the registered task interface')
            simulation = generators.generate(args.task, out / 'generated', **simulation)
            sources.extend(simulation.pop('sources'))
            libraries.extend(generators.libraries(args.task))
            summary['task'] = args.task
            summary['generator_manifest_sha256'] = digest(
                out / 'generated/generator_source/manifest.json')
        elif args.generate is not None:
            generator = out / 'generate.py'
            shutil.copyfile(args.generate, generator)
            spec = importlib.util.spec_from_file_location('task_generate', generator)
            module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            simulation = module.generate(out / 'generated', **simulation)
            sources.extend(simulation.pop('sources'))
            summary['generator_sha256'] = digest(generator)
        summary['simulation'] = simulate_hdl(
            sources, out / 'sim', load_config(resolve_pdk=False),
            top=args.tb_top, libraries=list(dict.fromkeys(libraries)), **simulation)
        summary['synthesis'] = 'failed'
        syn = run_synthesis(candidate, args.pdk_config, args.sdc, out / 'syn', top=args.top,
                            retime=args.retime, protect_modules=args.protect_module,
                            hold_corner=corner)
        summary['synthesis'] = syn
        summary['setup_budget'] = 'failed'
        check_timing(syn)
        summary['setup_budget'] = 'pass'
        pdk = load_pdk(args.pdk_config, hold_corner=corner)
        summary['mapped_simulation'] = simulate_hdl(
            [out/'syn/outputs/mapped.v', tb], out/'mapped_sim', load_config(resolve_pdk=False),
            top=args.tb_top, libraries=pdk['verilog'], standard_cells=True, **simulation)
        summary['status'] = 'pass'
    except (EvaluationError, OSError, ValueError, RuntimeError) as exc:
        summary['error'] = str(exc)
        print(f'FAIL: {exc}', file=sys.stderr)
    write_json(out / 'summary.json', summary)
    print(f"STATUS={summary['status'].upper()}")
    return 0 if summary['status'] == 'pass' else 1


if __name__ == '__main__':
    raise SystemExit(main())
