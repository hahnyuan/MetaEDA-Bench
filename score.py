"""Recompute MetaEDA scores from measured costs. This module does not judge designs."""

import argparse
import csv
import math
from collections import defaultdict
from decimal import Decimal, InvalidOperation
from pathlib import Path

DATA = Path(__file__).resolve().parent / "data"
STAGES = ("rtl-coding", "synthesis", "placement", "cts", "routing", "drv-fixing", "end-to-end")
LABELS = ("RTL", "Netlist", "Place", "CTS", "Route", "Repair", "End-to-end")
ZERO = {"failed", "timeout", "interrupted"}


def rows(path):
    with Path(path).open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream, strict=True)
        fields = reader.fieldnames or []
        if len(set(fields)) != len(fields):
            raise ValueError("Duplicate column in CSV header")
        for row in reader:
            if None in row or None in row.values():
                raise ValueError(f"Row {reader.line_num} does not match the header")
            yield row


def catalog():
    source = list(rows(DATA / "tasks.csv"))
    tasks = {(r["stage"], r["design"]): r for r in source}
    if len(tasks) != len(source):
        raise ValueError("Duplicate task in the reference catalog")
    designs = {design for _, design in tasks}
    if len(designs) != 15 or set(tasks) != {(s, d) for s in STAGES for d in designs}:
        raise ValueError("Expected the same 15 designs in all seven stages")
    return tasks


def decimal(raw):
    if "_" in str(raw):
        raise ValueError("Numeric fields must not contain underscores")
    return Decimal(str(raw))


def number(row, field):
    value = decimal(row[field])
    if not value.is_finite() or value < 0:
        raise ValueError(f"Invalid {field}: {value}")
    if field not in ("area_um2", "wire_um") and value != value.to_integral_value():
        raise ValueError(f"Expected an integer for {field}")
    if not value and field not in ("edits", "last_drc"):
        raise ValueError(f"{field} must be positive")
    if not math.isfinite(float(value)) or (value and not float(value)):
        raise ValueError(f"{field} is outside the supported range")
    return float(value)


def quality(task, trial):
    """A strict pass matching all reference costs earns task quality q = 1."""
    stage, status = task["stage"], trial["status"]
    hard = trial.get("hard_pass", "")
    if "hard_pass" in trial and not hard and stage != "end-to-end":
        raise ValueError("Missing hard_pass for a standalone task")
    if hard not in ("", "True", "False"):
        raise ValueError("Expected True, False or an empty hard_pass")
    if hard == "False" and status in ("pass", "partial"):
        raise ValueError("A credited submission must pass the hard checks")
    if hard == "True" and status in ZERO and (stage, status) != ("cts", "failed"):
        raise ValueError("Only CTS can pass the hard checks but earn zero")
    if status != "partial":
        for field in ("route_drc", "last_drc"):
            if trial.get(field) and decimal(trial[field]) != 0:
                raise ValueError(f"{field} applies only to partial routes")
    if status in ZERO:
        return 0.0
    if stage == "routing" and status == "partial":
        # The archived geometry metric and the last diagnostic can differ.
        pins, nets = number(task, "pins"), number(task, "nets")
        geometry = pins / (pins + 10 * number(trial, "route_drc"))
        return geometry * nets / (nets + number(trial, "last_drc"))
    if status != "pass" or stage not in STAGES:
        raise ValueError(f"Cannot score {status!r} in {stage}")
    if stage == "drv-fixing":
        n = number(task, "records")
        return (n + number(task, "edits")) / (n + number(trial, "edits"))

    def ratio(field):
        return number(task, field) / number(trial, field)

    if stage in ("rtl-coding", "synthesis", "placement"):
        return ratio("area_um2")
    wiring = math.sqrt(ratio("wire_um") * ratio("vias"))
    if stage == "end-to-end":
        return math.sqrt(ratio("area_um2") * wiring)
    return wiring


def points(values):
    """Shift before taking the geometric mean so zeroes count without erasing passes."""
    result = 100 * math.expm1(math.fsum(math.log1p(q) for q in values) / len(values))
    if not math.isfinite(result):
        raise ValueError("Aggregate score outside the supported range")
    return result


def score(trials):
    tasks = catalog()
    systems = defaultdict(dict)
    for line, trial in enumerate(trials, 2):
        try:
            name = trial["system"].strip()
            if "\n" in name or "\r" in name:
                raise ValueError("A system name must fit on one line")
            key = (trial["stage"], trial["design"])
            if not name or key not in tasks or key in systems[name]:
                raise ValueError(f"Missing system, unknown task or duplicate: {name} {key}")
            q = quality(tasks[key], trial)
            if not math.isfinite(q) or (q == 0 and trial["status"] not in ZERO):
                raise ValueError("Task quality outside the supported range")
            systems[name][key] = q
        except (ValueError, KeyError, TypeError, AttributeError, InvalidOperation) as error:
            raise ValueError(f"Row {line}: {error}") from error
    if not systems:
        raise ValueError("No trials found")
    for name, results in systems.items():
        missing = tasks.keys() - results.keys()
        if missing:
            raise ValueError(f"{name}: missing {len(missing)} tasks, including {min(missing)}")

    # Each stage has 15 trials, so all 105 trials have equal log weight.
    return {
        name: [points(results.values())] + [
            points([q for (s, _), q in results.items() if s == stage]) for stage in STAGES
        ]
        for name, results in systems.items()
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trials", nargs="?", type=Path, default=DATA / "trials.csv")
    try:
        scores = score(rows(parser.parse_args().trials))
    except (ValueError, OSError, csv.Error, OverflowError) as error:
        parser.error(str(error))
    print(f"{'System':25} {'Overall':>8}", *(f"{s:>8}" for s in LABELS))
    for name, values in scores.items():
        print(f"{name:25} {values[0]:8.1f}", *(f"{s:>8.1f}" for s in values[1:]))


if __name__ == "__main__":
    main()
