"""Resolve configured setup/hold views and their physical library paths."""
import json
from pathlib import Path
import re
import sys


def load_pdk(path, *, setup_corner=None, hold_corner=None):
    path = Path(path).resolve(strict=True)
    config = json.loads(path.read_text())
    if not isinstance(config, dict):
        raise ValueError('PDK config must be an object')
    corners = config.get('corners')
    setup = config.get('setup_corner') if setup_corner is None else setup_corner
    hold = config.get('hold_corner') if hold_corner is None else hold_corner
    views = {}

    def resolve_view(view, corner=None):
        if (path.parent / 'asap7').is_dir() and 'libraries' not in view:
            sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'env'))
            from pdk import resolve
            view = {**view, **resolve(path, corner=corner)}
        result = {key: value for key, value in view.items()
                  if key not in ('corners', 'setup_corner', 'hold_corner')}
        for key, names in (('liberty', view.get('libraries', view.get('liberty'))),
                           ('lef', view.get('lef', []))):
            if not isinstance(names, list) or (key == 'liberty' and not names):
                raise ValueError(f'PDK config requires a nonempty {key} array')
            if any(not isinstance(name, str) or not name for name in names):
                raise ValueError(f'{key} must contain paths as strings')
            result[key] = [str((path.parent / name).resolve(strict=True)) for name in names]
        return result

    if corners is not None or setup is not None or hold is not None:
        if not isinstance(corners, dict) or not corners:
            raise ValueError('Setup/hold selection requires a nonempty corners object')
        for name in (setup, hold):
            if not isinstance(name, str) or not re.fullmatch(r'[A-Za-z][A-Za-z0-9_]*', name):
                raise ValueError('Require setup_corner and hold_corner with valid view names')
            if name not in corners or not isinstance(corners[name], dict):
                raise ValueError(f'Corner not configured: {name}')
        for name in dict.fromkeys((setup, hold)):
            views[name] = resolve_view({**config, **corners[name]}, name)
            if not views[name]['lef']:
                raise ValueError('MMMC handoff requires nonempty lef paths')
        primary = views[setup]
    else:
        primary = resolve_view(config)
    return {**config, **primary, 'libraries': primary['liberty'],
            'setup_corner': setup, 'hold_corner': hold, 'analysis_views': views}
