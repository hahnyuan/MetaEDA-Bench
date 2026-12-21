"""Parse a deliberately small structural Verilog grammar before loading a submission.

This is a format validator, not an HDL security sandbox. Tool-use rules must be
checked by the surrounding benchmark runner, not inferred from a final netlist.
"""
import re
from pathlib import Path


TOKEN = re.compile(r"\\[^\s]+|[A-Za-z_][A-Za-z0-9_$]*|(?:\d+)?'[sS]?[bBoOdDhH][0-9a-fA-F_]+|'[01]|\d+|[()[\]{},;:.=\-]")
IDENT = re.compile(r'(?:[A-Za-z_][A-Za-z0-9_$]*|\\[^\s]+)\Z')
NUMBER = re.compile(r"(?:(?:\d+)?'[sS]?[bBoOdDhH][0-9a-fA-F_]+|'[01]|\d+)\Z")
RESERVED = set('module endmodule input output inout wire assign always always_comb always_ff initial reg logic parameter localparam generate endgenerate function task primitive specify supply0 supply1 tri genvar integer signed unsigned'.split())


CELL = re.compile(r'\bcell\s*\(\s*"?([A-Za-z_][\w$]*)"?\s*\)')
LATCH_GROUP = re.compile(r'\blatch\s*\(')


def library_cells(libraries, *, allow_latches=False):
    """Leaf cells a submission may instantiate.

    Level-sensitive latches (Liberty cells with a latch group, e.g. ASAP7
    DHL*/DLL*) are excluded by default: pipeline registers must be
    edge-triggered flip-flops. Pass allow_latches=True to get every cell.
    """
    cells = set()
    for path in libraries:
        text = Path(path).read_text()
        found = list(CELL.finditer(text))
        for i, match in enumerate(found):
            end = found[i + 1].start() if i + 1 < len(found) else len(text)
            if allow_latches or not LATCH_GROUP.search(text, match.end(), end):
                cells.add(match.group(1))
    if not cells:
        raise ValueError('No standard cells found in selected Liberty libraries')
    return cells


def library_symbols(models):
    """Include UDP/support module names: a candidate must not override simulation models."""
    names = set()
    for path in models:
        text = re.sub(r'//[^\n]*|/\*.*?\*/', ' ', Path(path).read_text(), flags=re.S)
        names.update(re.findall(r'\b(?:module|primitive)\s+([A-Za-z_][\w$]*)', text))
    return names


def tokens(source):
    source = re.sub(r'//[^\n]*|/\*.*?\*/', ' ', source, flags=re.S)
    source = re.sub(r'^\s*`timescale\s+\d+\s*(?:s|ms|us|ns|ps|fs)\s*/\s*\d+\s*(?:s|ms|us|ns|ps|fs)\s*$', '', source, flags=re.M)
    source = re.sub(r'^\s*`default_nettype\s+(?:none|wire)\s*$', '', source, flags=re.M)
    result = []
    end = 0
    for match in TOKEN.finditer(source):
        if source[end:match.start()].strip():
            raise ValueError(f'Unsupported netlist syntax near {source[end:match.start()+20]!r}')
        result.append(match[0]); end = match.end()
    if source[end:].strip():
        raise ValueError('Unsupported trailing netlist syntax')
    return result


class Parser:
    def __init__(self, source):
        self.items = tokens(source) + ['<eof>']
        self.i = 0

    def peek(self):
        return self.items[self.i]

    def take(self, expected=None):
        value = self.peek()
        if value == '<eof>' or (expected is not None and value != expected):
            raise ValueError(f'Expected {expected or "token"}, got {value}')
        self.i += 1
        return value

    def identifier(self):
        value = self.take()
        if not IDENT.fullmatch(value) or value in RESERVED:
            raise ValueError(f'Expected structural identifier, got {value}')
        return value.lstrip('\\')

    def integer(self):
        if self.peek() == '-':
            self.take('-')
        value = self.take()
        if not value.isdecimal():
            raise ValueError('Ranges require literal integer indices')

    def select(self):
        self.take('['); self.integer()
        if self.peek() == ':':
            self.take(':'); self.integer()
        self.take(']')

    def connection(self, *, lhs=False):
        if self.peek() == '{':
            self.take('{'); self.connection(lhs=lhs)
            while self.peek() == ',':
                self.take(','); self.connection(lhs=lhs)
            self.take('}')
        elif not lhs and NUMBER.fullmatch(self.peek()):
            self.take()
        else:
            self.identifier()
            if self.peek() == '[':
                self.select()

    def declaration(self):
        self.take()
        if self.peek() == 'wire':
            self.take('wire')
        if self.peek() == '[':
            self.select()
        self.identifier()
        while self.peek() == ',':
            self.take(','); self.identifier()
        self.take(';')

    def header(self):
        self.take('(')
        while self.peek() != ')':
            if self.peek() in ('input', 'output', 'inout'):
                self.take()
                if self.peek() == 'wire':
                    self.take('wire')
                if self.peek() == '[':
                    self.select()
            self.identifier()
            if self.peek() != ')':
                self.take(',')
        self.take(')'); self.take(';')

    def instance(self):
        kind = self.identifier()
        names = []
        while True:
            names.append(self.identifier())
            self.take('(')
            named = self.peek() == '.'
            ports = set()
            while self.peek() != ')':
                if named:
                    self.take('.')
                    port = self.identifier()
                    if port in ports:
                        raise ValueError(f'Duplicate named port: {port}')
                    ports.add(port)
                    self.take('(')
                    if self.peek() != ')':
                        self.connection()
                    self.take(')')
                else:
                    self.connection()
                if self.peek() != ')':
                    self.take(',')
            self.take(')')
            if self.peek() != ',':
                break
            self.take(',')
        self.take(';')
        return kind, names

    def parse(self):
        modules = {}
        while self.peek() != '<eof>':
            self.take('module'); name = self.identifier(); self.header()
            if name in modules:
                raise ValueError(f'Duplicate module: {name}')
            kinds, instances = [], set()
            while self.peek() != 'endmodule':
                if self.peek() in ('input', 'output', 'inout', 'wire'):
                    self.declaration()
                elif self.peek() == 'assign':
                    self.take('assign'); self.connection(lhs=True)
                    self.take('='); self.connection(); self.take(';')
                else:
                    kind, names = self.instance()
                    for instance in names:
                        if instance in instances:
                            raise ValueError(f'Duplicate instance: {instance}')
                        instances.add(instance)
                    kinds.extend([kind] * len(names))
            self.take('endmodule')
            modules[name] = kinds
        return modules


def check_structure(source, cells, top, *, reserved_names=()):
    modules = Parser(source).parse()
    if top not in modules:
        raise ValueError(f'Missing top module: {top}')
    reserved = {'testbench', 'stimulus', 'expected_design', 'verification', 'range_checker',
                'range_golden_checker', *reserved_names}
    for name in modules:
        if name in cells or name in reserved or re.match(r'(?:DW|CW)', name) \
                or re.match(r'(?:DHL|DLL)x\d', name):
            raise ValueError(f'Reserved module name: {name}')
    for name, kinds in modules.items():
        for kind in kinds:
            if kind not in modules and kind not in cells:
                raise ValueError(f'Unknown or forbidden cell/module {kind} in {name}')
    visiting, visited = set(), set()

    def visit(name):
        if name in visiting:
            raise ValueError('Recursive module hierarchy')
        if name in visited:
            return
        visiting.add(name)
        for kind in modules[name]:
            if kind in modules:
                visit(kind)
        visiting.remove(name); visited.add(name)
    visit(top)
    if visited != set(modules):
        raise ValueError('Submission contains modules unreachable from top')
    if not any(kind in cells for kinds in modules.values() for kind in kinds):
        raise ValueError('Submission contains no standard cells')
    return {'modules': sorted(modules), 'cell_types': sorted({k for v in modules.values() for k in v if k in cells})}
