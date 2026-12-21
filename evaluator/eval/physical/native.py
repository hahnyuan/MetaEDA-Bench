"""Native DEF import diagnostics and frozen physical geometry comparisons."""
from pathlib import Path
from collections import Counter
import re

from physical.clock_tree import tree


def import_diagnostics(directory):
    directory = Path(directory)
    log = directory / (directory.name + '-console.log')
    text = log.read_text() if log.is_file() else ''
    counts = Counter(re.findall(
        r'^[ \t]*(?:\*\*)?(ERROR|WARN)(?::[ \t]*|[ \t]+(?=\())(?:\(([^)]+)\):?[ \t]*)?([^\n]*)',
        text, re.M))
    diagnostics = [dict(severity=severity, code=code or None, message=message.strip(), count=count)
                   for (severity, code, message), count in sorted(counts.items())]
    return dict(log=str(log), diagnostics=diagnostics,
                errors=sorted({code for severity, code, _ in counts if severity == 'ERROR' and code}),
                warnings=sorted({code for severity, code, _ in counts if severity == 'WARN' and code}),
                discarded_geometry='IMPDF-120' in text or 'Remaining wire segments are ignored' in text)


def frozen_geometry(before, after, design, kind):
    _, clocks, _ = tree(design)

    def read(path):
        rows = []
        for line in Path(path).read_text().splitlines():
            net_hex, shape, geometry = line.split('\t', 2)
            net = bytes.fromhex(net_hex).decode()
            if shape in ('sWires', 'sVias') or (kind == 'routing' and net in clocks):
                rows.append((net, shape, geometry))
        return sorted(rows)

    if read(before) != read(after):
        raise ValueError('Frozen power or clock routing geometry changed')
