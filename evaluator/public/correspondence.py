"""Compare a submitted flat netlist with its physical signal endpoints."""

from collections import defaultdict
import re

from netlist.structure import Parser


class FlatNetlist(Parser):
    """Collect named pin connections while parsing the submitted cell netlist."""

    def __init__(self, source):
        super().__init__(source)
        if "assign" in self.items:
            raise ValueError("Use direct pin connections instead of aliases in the flat netlist")
        self.instances = {}
        self.nets = defaultdict(set)

    def instance(self):
        master = self.identifier()
        names = []
        while True:
            name = self.identifier()
            names.append(name)
            self.instances[name] = master
            self.take("(")
            while self.peek() != ")":
                self.take(".")
                pin = self.identifier()
                self.take("(")
                if self.peek() != ")":
                    start = self.i
                    self.connection()
                    net = "".join(self.items[start:self.i])
                    self.nets[net].add((name, pin))
                self.take(")")
                if self.peek() != ")":
                    self.take(",")
            self.take(")")
            if self.peek() != ",":
                break
            self.take(",")
        self.take(";")
        return master, names


def check_correspondence(layout, ports_file, source):
    """Compare signal endpoints before import can discard invalid geometry."""
    parsed = FlatNetlist(source)
    parsed.parse()
    nets = parsed.nets
    placed = {k: v for k, v in layout.cells.items() if not v.startswith("FILLER")}
    if not placed or placed != parsed.instances:
        raise ValueError("Instance names or masters differ between cells.v and top.def")

    ports = {}
    for direction, msb, group in re.findall(
        r"(input|output)\s+wire\s*(?:\[\s*(\d+):0\]\s*)?([\w ,]+)", ports_file.read_text()
    ):
        for name in filter(None, map(str.strip, group.split(","))):
            names = [name] if not msb else [f"{name}[{bit}]" for bit in range(int(msb) + 1)]
            for bit in names:
                ports[bit] = direction.upper()
                nets[bit].add(("PIN", bit))
    pins = layout.section("PINS")
    # Some accepted layouts express supplies only in SPECIALNETS.
    if set(pins) - {"VDD", "VSS"} != set(ports):
        raise ValueError("DEF signal ports differ from the specification")
    for name, direction in ports.items():
        pin = pins[name]
        if pin[pin.index("NET") + 1] != name or pin[pin.index("DIRECTION") + 1] != direction:
            raise ValueError(f"Incorrect connection or direction for pin {name}")
    if layout.endpoints() != nets:
        raise ValueError("Signal endpoints differ between cells.v and top.def")
    for name, record in layout.section("NETS").items():
        if len(nets[name]) > 1 and not {"ROUTED", "FIXED", "COVER"}.intersection(record):
            raise ValueError(f"Unrouted net: {name}")
