"""Check the evaluator image before a task starts. No EDA license is checked out."""

import argparse
import os
import subprocess
import sys

from .workspace import SUITE

PROBE = """
import platform
import shutil
import sys

if sys.version_info < (3, 10) or platform.machine() != "x86_64":
    sys.exit("Expected Python 3.10+ on x86-64")
missing = []
for name in ("vlib", "vlog", "vsim", "genus", "innovus"):
    path = shutil.which(name)
    print(f"{name:8} {path or 'missing'}")
    if not path:
        missing.append(name)
sys.exit(bool(missing))
"""


def main():
    argparse.ArgumentParser(description=__doc__).parse_args()
    if not (SUITE / "lib-ss").is_dir():
        sys.exit("Install ASAP7 first: python3 metaeda.py fetch")
    image = os.getenv("METAEDA_IMAGE")
    if not image:
        sys.exit("Set METAEDA_IMAGE to your licensed evaluator image")
    try:
        result = subprocess.run([
            "docker", "run", "--rm", "--user", f"{os.getuid()}:{os.getgid()}",
            "-e", "HOME=/tmp", "-w", "/work", image, "python3", "-c", PROBE,
        ])
    except OSError as error:
        sys.exit(str(error))
    sys.exit(result.returncode)


if __name__ == "__main__":
    main()
