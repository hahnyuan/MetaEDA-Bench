"""Inspect individual task outcomes and export unrounded quality values as CSV."""

import argparse
import csv
from pathlib import Path
import sys

from score import DATA, STAGES, catalog, quality, rows, score


def main():
    tasks = catalog()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trials", type=Path, nargs="?", default=DATA / "trials.csv")
    parser.add_argument("--design", choices=sorted({d for _, d in tasks}))
    parser.add_argument("--stage", choices=STAGES)
    args = parser.parse_args()
    try:
        records = list(rows(args.trials))
        score(records)  # Validate the full panel before selecting rows.
    except (ValueError, OSError, csv.Error, OverflowError) as error:
        parser.error(str(error))

    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["system", "stage", "design", "status", "hard_pass", "strict_pass", "q"])
    for row in records:
        stage, design = row["stage"], row["design"]
        if (args.stage and args.stage != stage) or (args.design and args.design != design):
            continue
        writer.writerow([row["system"].strip(), stage, design, row["status"], row.get("hard_pass", ""),
                         row["status"] == "pass", quality(tasks[stage, design], row)])


if __name__ == "__main__":
    main()
