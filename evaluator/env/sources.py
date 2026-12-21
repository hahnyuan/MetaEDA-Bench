"""Read submodule identity."""
import json
from pathlib import Path
import subprocess


def identity(source):
    source = Path(source)
    if (source/'.git').exists():
        def git(*args):
            return subprocess.check_output(['git', '-C', str(source), *args], text=True).strip()
        return {'commit': git('rev-parse', 'HEAD'),
                'repository': git('config', '--get', 'remote.origin.url')}
    stamp = source/'.source.json'
    if stamp.is_file():
        return json.loads(stamp.read_text())
    raise ValueError(f'Submodule missing: {source}; run git submodule update --init --recursive')
