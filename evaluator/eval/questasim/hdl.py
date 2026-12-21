"""Run a standalone HDL testbench with an explicit completion record."""
from pathlib import Path
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from common import EvaluationError, digest, execute, tool, write_json
from questasim.range_golden import prepare_checker


def simulate_hdl(sources, out, config, *, top, libraries=(), plusargs=(),
                 verification_mode=None, stimulus=None, golden=None,
                 standard_cells=False):
    """TB must write exactly 'PASS' to result.txt after all checks finish.

    $fatal, a simulator error, timeout, or missing completion is a failure.
    External modes snapshot data and supply reserved plusargs. range-golden
    generates a public checker that the caller's TB must instantiate; other
    modes leave comparison and completion to the TB.
    Sources/TB are trusted evaluation inputs, not a sandbox for hostile HDL.
    """
    if verification_mode not in (None, 'golden', 'compare', 'range-golden'):
        raise EvaluationError('Unknown verification mode', 'invalid')
    if verification_mode is None:
        if stimulus is not None or golden is not None:
            raise EvaluationError('External data requires a verification mode', 'invalid')
    elif stimulus is None or (verification_mode in ('golden', 'range-golden') and golden is None):
        raise EvaluationError('Verification mode requires stimulus and, for golden, golden data', 'invalid')
    elif verification_mode == 'compare' and golden is not None:
        raise EvaluationError('compare mode forbids golden data', 'invalid')
    plusargs = list(plusargs)
    reserved = ('VERIFY_MODE', 'STIMULUS_FILE', 'GOLDEN_FILE')
    for arg in plusargs:
        if any(part.split('=', 1)[0] in reserved for part in arg.split('+')[1:]):
            raise EvaluationError('Reserved verification plusarg: ' + arg, 'invalid')
    data_files = {}
    for name, path in (('stimulus', stimulus), ('golden', golden)):
        if path is not None:
            source = Path(path).resolve(strict=True)
            if not source.is_file():
                raise EvaluationError(f'{name} must be a regular file', 'invalid')
            data_files[name] = source
    out = Path(out).resolve()
    out.mkdir(parents=True, exist_ok=False)
    data_inputs = {}
    if verification_mode is not None:
        (out / 'inputs').mkdir()
        plusargs.append(f'+VERIFY_MODE={verification_mode}')
        for name, source in data_files.items():
            relative = f'inputs/{name}.txt'
            snapshot = out / relative
            shutil.copyfile(source, snapshot)
            data_inputs[name] = {'source': str(source), 'snapshot': relative,
                                 'sha256': digest(snapshot)}
            plusargs.append(f'+{name.upper()}_FILE={relative}')
        write_json(out / 'verification.json', {
            'mode': verification_mode, 'inputs': data_inputs})
    files = [Path(p).resolve(strict=True) for p in [*libraries, *sources]]
    for path in files:
        if path.name == 'testbench.v':
            for asset in sorted((path.parent/'assets').glob('*.mem')):
                shutil.copyfile(asset, out/asset.name)
    range_contract = None
    if verification_mode == 'range-golden':
        try:
            if not (out / 'inputs/stimulus.txt').read_text().strip():
                raise ValueError('Range golden requires nonempty stimulus')
            checker, memory, range_contract = prepare_checker(out / 'inputs/golden.txt', out)
        except ValueError as exc:
            raise EvaluationError(str(exc), 'invalid') from exc
        files.append(checker)
        range_contract['memory_sha256'] = digest(memory)
        write_json(out / 'range_contract.json', range_contract)
    timeout = config['timeouts_sec']['sim']
    work = out / 'work'
    execute([tool('vlib', config), work], out / 'vlib.log', timeout, cwd=out)
    execute([tool('vlog', config), '-sv', '-work', work, *files],
            out / 'compile.log', timeout, cwd=out, failure='invalid')
    (out / 'run.do').write_text(
        'onerror {quit -code 1}\nonbreak {quit -code 1}\nrun -all\nquit -code 0\n')
    elapsed = execute(
        [tool('vsim', config), '-c', '-onfinish', 'exit', '-lib', work, top,
         '-do', 'run.do', *(['-cellimmeval', '+no_notifier'] if standard_cells else []), *plusargs],
        out / 'sim.log', timeout, cwd=out, failure='invalid')
    result = out / 'result.txt'
    if not result.is_file() or result.read_text().strip() != 'PASS':
        raise EvaluationError(f'TB did not complete successfully; see {out}', 'invalid')
    if range_contract is not None:
        receipt = out / 'range_result.txt'
        if not receipt.is_file() or receipt.read_text().strip() != 'PASS':
            raise EvaluationError(f'Range checker did not complete; see {out}', 'invalid')
    summary = {'status': 'pass', 'method': 'questasim_hdl', 'top': top,
               'elapsed_sec': elapsed, 'plusargs': list(plusargs),
               'standard_cells': standard_cells,
               'inputs_sha256': {str(p): digest(p) for p in files}}
    summary['verification'] = {'mode': verification_mode, 'inputs': data_inputs}
    if range_contract is not None:
        summary['range_contract'] = range_contract
    write_json(out / 'simulation.json', summary)
    return summary
