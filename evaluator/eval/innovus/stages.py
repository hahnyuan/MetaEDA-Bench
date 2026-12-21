"""ASAP7 reference implementation and fixed physical-design environment."""
import argparse
import json
from pathlib import Path
import re
import shutil
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'eval'))
from common import execute, digest, new_run, write_json
from pdk_config import load_pdk


def quote(value):
    return '{' + str(value).replace('\\', '/').replace('}', '\\}') + '}'


def prepare(out, *, netlist, sdc, top, input_kind='netlist', density=.40,
            mode='reference', candidate='', core=(), constraints='', restore_db='', frozen_input=''):
    out = Path(out).resolve()
    pdk = load_pdk(ROOT/'env/asap7.json')
    inputs = out/'inputs'; inputs.mkdir()
    scripts = out/'scripts'; scripts.mkdir()
    for script in (ROOT/'eval/innovus/templates').glob('*.tcl'):
        shutil.copyfile(script, scripts/script.name)
    shutil.copyfile(ROOT/'eval/genus/templates/physical_syn.tcl', scripts/'syn.tcl')
    for name, path in [('design.v', netlist), ('timing.sdc', sdc)]:
        shutil.copyfile(path, inputs/name)
    # Only Pad pitch is corrected: Pad is unused; its original pitch is smaller
    # than the layer's 2 um spacing. Keep all routing/DRC rules unchanged.
    tech = Path(pdk['lef'][0]).read_text()
    tech = re.sub(r'(LAYER Pad\b.*?PITCH\s+)0\.08\s+0\.08',
                  r'\g<1>2.04 2.04', tech, flags=re.S)
    (inputs/'technology.lef').write_text(tech)
    lefs = [inputs/'technology.lef', *pdk['lef'][1:]]
    values = dict(root=ROOT, out=out, top=top, netlist=inputs/'design.v',
                  sdc=inputs/'timing.sdc', input_kind=input_kind, density=density,
                  mode=mode, candidate=candidate, constraints=constraints, restore_db=restore_db, frozen_input=frozen_input,
                  qrc=ROOT/'env/asap7/qrc/qrcTechFile_typ03_unscaledV02')
    lines = [f'set {k} {quote(v)}' for k, v in values.items()]
    lines += ['set lefs [list '+ ' '.join(map(quote, lefs))+']',
              'set core [list '+' '.join(map(str, core))+']']
    for corner in ('SS', 'FF'):
        lines.append(f'set libs_{corner} [list '+ ' '.join(
            map(quote, pdk['analysis_views'][corner]['liberty']))+']')
    (out/'config.tcl').write_text('\n'.join(lines)+'\n')
    write_json(out/'manifest.json', {
        'top': top, 'mode': mode, 'input_kind': input_kind,
        'inputs': {n: digest(inputs/n) for n in ('design.v', 'timing.sdc', 'technology.lef')},
        'pdk': {str(Path(p).name): digest(p) for p in [*pdk['lef'], *pdk['verilog'], values['qrc'],
            *pdk['analysis_views']['SS']['liberty'], *pdk['analysis_views']['FF']['liberty']]},
        'scripts': {p.name: digest(p) for p in sorted(scripts.iterdir())}})
    return out


def stage(out, name, *, timeout=7200):
    out = Path(out).resolve()
    work = out/name; work.mkdir(exist_ok=True)
    binary = 'genus' if name == 'syn' else 'innovus'
    for part in (('route', 'opt') if name == 'route' else (name,)):
        execute([binary, '-no_gui', '-batch',
                 *([] if binary == 'genus' else ['-abort_on_error']),
                 '-files', out/'scripts'/f'{name}.tcl', '-log', work/part],
                work/f'{part}-console.log', timeout, cwd=out,
                env={'PNR_CONFIG': out/'config.tcl', 'PNR_ROOT': ROOT, 'ROUTE_PASS': part})
        version = re.search(r'Version:\s*v?([0-9][\w.-]+)', (work/f'{part}-console.log').read_text())[1]
        expected = '23.14-s090_1' if binary == 'genus' else '23.14-s088_1'
        if version != expected:
            raise ValueError(f'{binary}: require {expected}, received {version}')
    marker = work/'complete'
    if not marker.is_file():
        raise RuntimeError(f'{name} did not export its completion marker; see {work}')


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--netlist', type=Path, required=True)
    ap.add_argument('--sdc', type=Path, required=True)
    ap.add_argument('--top', required=True)
    ap.add_argument('--output', type=Path, required=True)
    ap.add_argument('--input-kind', choices=['netlist', 'rtl'], default='netlist')
    ap.add_argument('--density', type=float, default=.4)
    ap.add_argument('--core', type=float, nargs=2, default=())
    ap.add_argument('--mode', choices=['reference', 'floorplan'], default='reference')
    args = ap.parse_args()
    out = new_run(args.output)
    prepare(out, **{k: v for k, v in vars(args).items() if k != 'output'})
    for name in (('syn', 'place') if args.mode == 'floorplan' else ('syn', 'place', 'cts', 'route')):
        print(f'STAGE={name} OUTPUT={out}', flush=True)
        stage(out, name)


if __name__ == '__main__':
    main()
