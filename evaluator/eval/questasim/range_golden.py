"""FP32 range-golden contracts; no host floating-point arithmetic is used."""
from dataclasses import dataclass
from pathlib import Path
import re


MAX_FINITE = 0x7f7fffff
KINDS = {'finite_range': 0, 'exact_bits': 1, 'quiet_nan': 2}
ZERO_SIGNS = {'any': 0, 'positive': 1, 'negative': 2}


def finite_rank(bits):
    """Numeric order with both zero encodings sharing rank zero."""
    return -(bits & 0x7fffffff) if bits & 0x80000000 else bits


def _bits(value):
    if type(value) is not int or not 0 <= value <= 0xffffffff:
        raise ValueError('Expected a 32-bit unsigned integer bit pattern')
    return value


def ulp_bounds(correctly_rounded_bits, steps):
    """Move N representable-value steps; collapse signed zero, clip at finite limits.

    Input must already be a correctly rounded finite binary32 result. This does
    not compute mathematical truth or measure error relative to an exact real.
    """
    bits = _bits(correctly_rounded_bits)
    if bits & 0x7f800000 == 0x7f800000:
        raise ValueError('ULP bounds require a finite result; use a special-value record')
    if type(steps) is not int or steps < 0:
        raise ValueError('steps must be a nonnegative integer')
    rank = finite_rank(bits)
    def encode(n):
        return (0x80000000 | -n) if n < 0 else n
    return (encode(max(-MAX_FINITE, rank - steps)),
            encode(min(MAX_FINITE, rank + steps)))


@dataclass(frozen=True)
class Record:
    kind: str
    lower: int = 0
    upper: int = 0
    zero_sign: str = 'any'
    status_expected: int = 0
    status_mask: int = 0


def parse_golden(text):
    """Parse v1 TXT; reject blanks, comments, missing fields and noncanonical fields."""
    lines = text.splitlines()
    if not lines:
        raise ValueError('Empty range golden')
    header = lines[0].split()
    if (len(header) != 3 or header[:2] != ['range-golden-v1', 'fp32']
            or not re.fullmatch(r'0|[1-9][0-9]*', header[2])):
        raise ValueError('Expected header: range-golden-v1 fp32 STATUS_WIDTH')
    width = int(header[2])
    if width > 4096:
        raise ValueError('Status width must be 0..4096 bits')
    records = []
    def hex_value(token, bits):
        if not re.fullmatch(r'[0-9a-fA-F]{%d}' % ((bits + 3) // 4), token):
            raise ValueError(f'Expected {(bits + 3) // 4} hexadecimal digits')
        value = int(token, 16)
        if value >= 1 << bits:
            raise ValueError('Value exceeds declared width')
        return value
    for number, line in enumerate(lines[1:], 2):
        try:
            fields = line.split()
            if len(fields) != 6:
                raise ValueError('Expected six fields')
            kind, lo, hi, zero, expected, mask = fields
            if kind not in KINDS:
                raise ValueError('Unknown record kind')
            lower = upper = 0
            zero_sign = 'any'
            if kind == 'finite_range':
                lower, upper = hex_value(lo, 32), hex_value(hi, 32)
                if any(x & 0x7f800000 == 0x7f800000 for x in (lower, upper)):
                    raise ValueError('Range endpoints must be finite')
                if finite_rank(lower) > finite_rank(upper):
                    raise ValueError('Reversed finite range')
                if zero not in ZERO_SIGNS:
                    raise ValueError('Unknown zero sign')
                zero_sign = zero
            elif kind == 'exact_bits':
                lower = hex_value(lo, 32)
                if hi != '-' or zero != '-':
                    raise ValueError('exact_bits requires - for upper and zero sign')
            elif (lo, hi, zero) != ('-', '-', '-'):
                raise ValueError('quiet_nan requires - for both bounds and zero sign')
            if width:
                status_expected, status_mask = hex_value(expected, width), hex_value(mask, width)
            else:
                if (expected, mask) != ('-', '-'):
                    raise ValueError('Zero status width requires - -')
                status_expected = status_mask = 0
            records.append(Record(kind, lower, upper, zero_sign, status_expected, status_mask))
        except ValueError as exc:
            raise ValueError(f'Range golden line {number}: {exc}') from exc
    if not records:
        raise ValueError('Range golden must contain at least one record')
    return width, records


def write_golden(path, records, *, status_width=0):
    """Serialize records and validate the complete contract before writing."""
    if type(status_width) is not int or not 0 <= status_width <= 4096:
        raise ValueError('Status width must be 0..4096 bits')
    lines = [f'range-golden-v1 fp32 {status_width}']
    for r in records:
        if r.kind == 'finite_range':
            values = f'{_bits(r.lower):08x} {_bits(r.upper):08x} {r.zero_sign}'
        elif r.kind == 'exact_bits':
            values = f'{_bits(r.lower):08x} - -'
        elif r.kind == 'quiet_nan':
            values = '- - -'
        else:
            raise ValueError('Unknown record kind')
        if any(type(x) is not int or not 0 <= x < (1 << status_width)
               for x in (r.status_expected, r.status_mask)):
            raise ValueError('Status exceeds declared width')
        digits = (status_width + 3) // 4
        status = (f'{r.status_expected:0{digits}x} {r.status_mask:0{digits}x}'
                  if status_width else '- -')
        lines.append(f'{r.kind} {values} {status}')
    text = '\n'.join(lines) + '\n'
    parse_golden(text)
    Path(path).write_text(text)


def prepare_checker(golden, out):
    """Generate the checker and packed memory from the snapshotted TXT contract."""
    width, records = parse_golden(Path(golden).read_text())
    out = Path(out)
    port_width = max(1, width)
    packed_width = 68 + 2 * port_width
    memory = out / 'range_golden.mem'
    words = []
    for r in records:
        word = KINDS[r.kind]
        for bits, value in ((32, r.lower), (32, r.upper), (2, ZERO_SIGNS[r.zero_sign]),
                            (port_width, r.status_expected), (port_width, r.status_mask)):
            word = (word << bits) | value
        words.append(f'{word:0{(packed_width + 3) // 4}x}')
    memory.write_text('\n'.join(words) + '\n')
    template = Path(__file__).with_name('range_golden_checker.sv').read_text()
    source = out / 'range_golden_checker.sv'
    source.write_text(template.replace('@COUNT@', str(len(records)))
                      .replace('@STATUS_WIDTH@', str(port_width)))
    return source, memory, {'format': 'range-golden-v1', 'status_width': width,
                            'record_count': len(records)}
