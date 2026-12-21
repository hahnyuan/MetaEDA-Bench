"""Resolve ASAP7 submodule views; cache only decompressed Liberty files."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile

from sources import identity


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def resolve(assets_path=None, cache=None, *, install=False, corner=None):
    assets_path = Path(assets_path or Path(__file__).with_name('asap7.json'))
    assets = json.loads(assets_path.read_text())
    if 'corners' in assets:
        if corner is None:
            setup, hold = assets['setup_corner'], assets['hold_corner']
            views = {name: resolve(assets_path, cache, install=install, corner=name)
                     for name in dict.fromkeys((setup, hold))}
            return {**views[setup], 'corners': views,
                    'setup_corner': setup, 'hold_corner': hold}
        if corner not in assets['corners']:
            raise ValueError(f'Corner not configured: {corner}')
        assets = {**assets, **assets['corners'][corner], 'corner': corner}
    elif corner is not None and corner != assets['corner']:
        raise ValueError(f'Corner not configured: {corner}')
    source = assets_path.parent/'asap7'
    info = identity(source)
    cache = Path(cache or os.environ.get('DATAPATH_BENCH_PDK_CACHE', Path.home()/'.cache/datapath-bench/pdk'))
    result = {key: [str(source/p) for p in assets[key]] for key in ('lef', 'verilog')}
    result['liberty'] = []
    for name in assets['liberty']:
        archive_path = source/(name+'.7z')
        folder = cache/sha256(archive_path)
        target = folder/Path(name).name
        checksum = folder/'sha256'
        if install:
            import py7zr
            cache.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(dir=cache) as temp:
                with py7zr.SevenZipFile(archive_path) as archive:
                    if archive.getnames() != [target.name]:
                        raise ValueError(f'Unexpected archive members: {archive_path}')
                    archive.extractall(path=temp)
                folder.mkdir(exist_ok=True)
                extracted = Path(temp)/target.name
                expected = sha256(extracted)
                extracted.replace(target)
                stamp = Path(temp)/'sha256'
                stamp.write_text(expected)
                stamp.replace(checksum)
        if not target.is_file() or not checksum.is_file() or sha256(target) != checksum.read_text():
            raise ValueError(f'ASAP7 Liberty cache missing or changed: {target}; run python env/pdk.py')
        result['liberty'].append(str(target))
    for path in result['lef'] + result['verilog']:
        if not Path(path).is_file():
            raise ValueError(f'ASAP7 asset missing: {path}; run git submodule update --init --recursive')
    result.update(combinational_liberty_count=assets['combinational_liberty_count'],
                  pdk={'corner': assets['corner'], 'vt': assets['vt'],
                       'source': info['repository'], 'commit': info['commit']})
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cache', type=Path, help='Override DATAPATH_BENCH_PDK_CACHE')
    parser.add_argument('--check', action='store_true', help='Check without extracting files')
    parser.add_argument('--corner', help='Prepare one configured corner (default: setup and hold corners)')
    args = parser.parse_args()
    config = resolve(cache=args.cache, install=not args.check, corner=args.corner)
    for name, view in config.get('corners', {config['pdk']['corner']: config}).items():
        print(f'ASAP7 {view["pdk"]["commit"]} {name}: {len(view["liberty"])} Liberty views ready')
