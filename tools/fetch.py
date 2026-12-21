"""Install the pinned technology views; tasks and evaluators live in Git."""

import hashlib
from pathlib import Path
import shutil
import tarfile
import tempfile
import urllib.error
import urllib.request

from .workspace import ROOT, SUITE

URL = "https://github.com/hahnyuan/MetaEDA-Bench/releases/download/v1.1.0/metaeda-asap7.tar.gz"
DIGEST = "eaa6abd529c4e335f52fb93185c48986718dd46e3d8e11579ed78fa0145977f8"


def fetch(archive=None):
    """Verify the archive before extracting regular files into a new directory."""
    if SUITE.exists():
        raise FileExistsError(f"ASAP7 already installed: {SUITE}")
    with tempfile.TemporaryDirectory(dir=ROOT) as temp:
        temp = Path(temp)
        if archive is None:
            archive = temp / "suite.tar.gz"
            try:
                with urllib.request.urlopen(URL, timeout=120) as src, archive.open("wb") as dst:
                    shutil.copyfileobj(src, dst)
            except urllib.error.HTTPError as error:
                if error.code not in (401, 403, 404):
                    raise
                raise ValueError(
                    "Download metaeda-asap7.tar.gz from the v1.1.0 release while signed in, "
                    "then run: python3 metaeda.py fetch /path/to/metaeda-asap7.tar.gz"
                ) from error
        with archive.open("rb") as stream:
            checksum = hashlib.sha256()
            for block in iter(lambda: stream.read(1024 * 1024), b""):
                checksum.update(block)
            if checksum.hexdigest() != DIGEST:
                raise ValueError("Unexpected ASAP7 checksum; check the release version")
            stream.seek(0)
            with tarfile.open(fileobj=stream, mode="r:gz") as tar:
                for entry in tar:
                    path = Path(entry.name)
                    if not entry.isfile() or path.is_absolute() or ".." in path.parts:
                        raise ValueError(f"Unexpected archive entry: {entry.name}")
                    target = temp / "suite" / path
                    target.parent.mkdir(parents=True, exist_ok=True)
                    with tar.extractfile(entry) as src, target.open("xb") as dst:
                        shutil.copyfileobj(src, dst)
        suite = temp / "suite"
        ss = suite / "lib-ss"
        ss.mkdir()
        for lib in (suite / "lib-cache").glob("*/*_SS_*.lib"):
            (ss / lib.name).symlink_to(Path("..") / lib.relative_to(suite))
        if len(list(ss.glob("*.lib"))) != 15 or not (suite / "asap7-cells/cells.json").is_file():
            raise ValueError("Incomplete ASAP7 library")
        suite.rename(SUITE)
    print(f"Installed ASAP7 in {SUITE}")
