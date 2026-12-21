#!/usr/bin/env python3
"""Browse MetaEDA tasks, prepare a workspace or call a public check."""

import argparse
from pathlib import Path
import subprocess
import sys
import tarfile

from score import STAGES, catalog
from tools.check import check
from tools.fetch import fetch
from tools.workspace import prepare


def main():
    tool = Path(sys.argv[0]).name
    if tool in ("check.sh", "floorplan.sh", "check.py"):
        check(Path.cwd(), sys.argv[1:], tool == "floorplan.sh")
        return

    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="command", required=True)
    download = actions.add_parser("fetch", help="install the ASAP7 library once")
    download.add_argument("archive", type=Path, nargs="?", help="optional local archive")
    listing = actions.add_parser("list", help="list matching tasks and their time limits")
    listing.add_argument("--stage", choices=STAGES)
    listing.add_argument("--design", choices=sorted({d for _, d in catalog()}))
    init = actions.add_parser("init", help="create a workspace for one task")
    init.add_argument("stage", choices=STAGES)
    init.add_argument("design", choices=sorted({d for _, d in catalog()}))
    init.add_argument("dest", type=Path)
    args = parser.parse_args()
    if args.command == "list":
        for (stage, design), task in catalog().items():
            if (args.stage and args.stage != stage) or (args.design and args.design != design):
                continue
            print(f"{stage:13} {design:18} {task['minutes']:>3} min   L{task['level']}")
    elif args.command == "fetch":
        fetch(args.archive)
    else:
        prepare(args.stage, args.design, args.dest)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
    except (ValueError, OSError, tarfile.TarError) as error:
        sys.exit(str(error))
