"""Shared process execution, immutable run directories, and provenance."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import time
from datetime import datetime, timezone
from uuid import uuid4

ROOT = Path(__file__).resolve().parents[1]

class EvaluationError(Exception):
    def __init__(self, message, status="error"):
        super().__init__(message)
        self.status = status


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def tool_version(report):
    """Record the Cadence build when available; it is not an acceptance criterion."""
    with Path(report).open(errors="replace") as stream:
        for line in stream:
            match = re.search(r"(?:Genus\(TM\) Synthesis Solution|Version:)\s*v?([0-9][\w.-]+)", line)
            if match:
                return match[1]
    return None


def write_json(path, value):
    path = Path(path)
    temp = path.with_suffix(path.suffix + ".tmp")
    temp.write_text(json.dumps(value, indent=2, sort_keys=True, allow_nan=False) + "\n")
    temp.replace(path)


def execute(args, log, timeout, cwd=None, env=None, failure="error"):
    """Bound the entire process group; keep diagnostics even on failure."""
    log = Path(log)
    log.parent.mkdir(parents=True, exist_ok=True)
    process_env = os.environ.copy()
    if env:
        process_env.update({key: str(value) for key, value in env.items()})
    started = time.monotonic()
    with log.open("w") as stream:
        try:
            proc = subprocess.Popen([str(a) for a in args], cwd=cwd, env=process_env,
                                    stdout=stream, stderr=subprocess.STDOUT, start_new_session=True)
        except OSError as exc:
            raise EvaluationError(str(exc)) from exc
        try:
            code = proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired as exc:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.wait()
            raise EvaluationError(f"Timeout after {timeout}s; see {log}", "timeout") from exc
    if code:
        raise EvaluationError(f"Process exited {code}; see {log}", failure)
    return time.monotonic() - started

def load_config(path=None, *, resolve_pdk=True):
    config = json.loads(Path(path or ROOT / "eval/config.json").read_text())
    if path is None and os.environ.get("DATAPATH_BENCH_TOOL_PREFIX"):
        config["tool_prefix"] = str(Path(os.environ["DATAPATH_BENCH_TOOL_PREFIX"]).expanduser().resolve())
    if not resolve_pdk:
        return config
    import sys
    sys.path.insert(0, str(ROOT / "env"))
    from pdk import resolve
    try:
        config.update(resolve(ROOT / config["pdk_assets"]))
    except (OSError, ValueError) as exc:
        raise EvaluationError(str(exc)) from exc
    return config


def new_run(output=None, *, base=None):
    path = Path(output).resolve() if output else (Path(base) if base else ROOT / 'data' / 'eval' / 'runs') / (
        datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ-") + uuid4().hex[:8]
    )
    path = path.resolve()
    path.mkdir(parents=True, exist_ok=False)
    return path


def tool(name, config):
    # Explicit environment selection takes priority; Genus stays on the licensed PATH.
    prefix = Path(config["tool_prefix"]) / "bin" / name
    found = shutil.which(name) if (name == "genus" or
        (name in {"vlog", "vlib", "vsim"} and not os.environ.get("DATAPATH_BENCH_TOOL_PREFIX"))) else None
    if found:
        return found
    if prefix.is_file():
        return str(prefix)
    found = shutil.which(name)
    if not found:
        raise EvaluationError(f"Tool unavailable: {name}; run bash env/setup.sh")
    return found
