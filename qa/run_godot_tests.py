#!/usr/bin/env python3
"""Run native Godot 4.4.1 regressions without touching the checkout or real saves.

This is a native logic/UI gate, not a WebGL or custom Web-template compatibility test.
CI downloads the pinned official Linux runtime. --godot reuses an explicit local runtime.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import signal
import subprocess
import tempfile
import time
import urllib.request
import zipfile


GODOT_VERSION = "4.4.1.stable.official.49a5bc7b6"
GODOT_BINARY = "Godot_v4.4.1-stable_linux.x86_64"
GODOT_URL = f"https://github.com/godotengine/godot/releases/download/4.4.1-stable/{GODOT_BINARY}.zip"
# Official 4.4.1-stable/SHA512-SUMS.txt. Pin the checksum rather than trusting a fresh download of it.
GODOT_SHA512 = (
    "ef4e76880a514257175544952c61191106fdef3095b909bafed9fcbeb230c3e553"
    "3920a0f3012882dd4bbde83028a67549825794e2d2c3cf76eba7918b71370e"
)
TESTS = {
    "battle_feedback_test": "BATTLE_FEEDBACK_PASS",
    "commission_revisit_test": "COMMISSION_REVISIT_PASS",
    "pet_outing_test": "PET_OUTING_PASS",
    "field_journal_test": "FIELD_JOURNAL_PASS",
    "wild_match_test": "WILD_MATCH_PASS",
    "image_create_empty_smoke": "IMAGE_CREATE_EMPTY_OK",
    "load_main_script_smoke": "MAIN_SCRIPT_LOAD_OK class=GDScript",
    "save_hardening_test": "SAVE_HARDENING_PASS",
    "round1_trust_test": "ROUND1_TRUST_PASS",
    "bootfix_capture_import_test": "BOOTFIX_CAPTURE_IMPORT_PASS",
    "upload_mailbox_test": "UPLOAD_MAILBOX_PASS",
    "sample_capture_flow_test": "SAMPLE_CAPTURE_FLOW_PASS",
    "save_transaction_test": "SAVE_TRANSACTION_PASS",
    "save_recovery_restart_test": "SAVE_RECOVERY_RESTART_PASS",
    "import_session_boundary_test": "IMPORT_SESSION_BOUNDARY_PASS",
    "mobile_layout_test": "MOBILE_LAYOUT_PASS",
    "photo_pattern_test": "PHOTO_PATTERN_PASS",
    "partner_growth_test": "PARTNER_GROWTH_PASS",
    "skill_trial_test": "SKILL_TRIAL_PASS",
    "world_test": "WORLD_PASS",
    "tactic_test": "TACTIC_PASS",
}
# The layout matrix and the five animated trial flows can take over a minute
# with the production fonts. Still require a clean exit and completion marker.
DEFAULT_TEST_TIMEOUT = 60
TEST_TIMEOUTS = {"mobile_layout_test": 120, "skill_trial_test": 150}
TEST_SUPPORT = {
    "tactic_test": ["battle_feedback_main.gd", "wild_match_main.gd"],
    "battle_feedback_test": ["battle_feedback_main.gd"],
    "wild_match_test": ["wild_match_main.gd"],
    "save_transaction_test": ["save_transaction_main.gd"],
    "import_session_boundary_test": ["import_session_boundary_main.gd"],
    "upload_mailbox_test": ["upload_mailbox_main.gd"],
}
ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
SCRIPT_ERROR = re.compile(r"SCRIPT ERROR:|\b(?:Parse|Parser|Compile) Error:", re.IGNORECASE)
FAIL_MARKER = re.compile(r"^(?:FAIL(?:\s|$)|[A-Z][A-Z0-9_]*_FAIL(?:\s|$))")
EXPECTED_CORRUPT_JSON = "ERROR: Parse JSON failed. Error at line 0: Expected key"


@dataclass
class Result:
    returncode: int
    output: str
    timed_out: bool = False


def run_process(command: list[str], cwd: Path, env: dict[str, str], timeout: float, log: Path) -> Result:
    """Keep stderr in sequence with stdout and kill the process group on timeout."""
    with subprocess.Popen(
        command, cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, errors="replace", start_new_session=(os.name == "posix"),
    ) as process:
        timed_out = False
        try:
            output, _ = process.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            timed_out = True
            if os.name == "posix":
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass  # The child may have exited just as the timeout fired.
            else:
                process.kill()
            output, _ = process.communicate()
        log.write_text(output, encoding="utf-8")
        return Result(process.returncode, output, timed_out)


def failures(result: Result, marker: str | None = None, *, corrupt_save_test: bool = False) -> list[str]:
    lines = [ANSI.sub("", line).strip() for line in result.output.splitlines()]
    problems = []
    if result.timed_out:
        problems.append("process timed out")
    if result.returncode != 0:
        problems.append(f"exit code {result.returncode}")
    if marker and marker not in lines:
        problems.append(f"missing completion marker: {marker}")
    allowed_json_errors = (
        1 if corrupt_save_test and "PASS corrupt_backup" in lines and "SAVE_HARDENING_PASS" in lines else 0
    )
    for line in lines:
        if SCRIPT_ERROR.search(line) or FAIL_MARKER.match(line):
            problems.append(line)
        elif line.startswith("ERROR:"):
            # This one negative fixture deliberately parses corrupt DATA JSON. Never allow
            # SCRIPT ERROR, a GDScript parse/compile error, another error, or a second occurrence.
            if line == EXPECTED_CORRUPT_JSON and allowed_json_errors:
                allowed_json_errors -= 1
            else:
                problems.append(line)
    return list(dict.fromkeys(problems))


def download_runtime(destination: Path) -> Path:
    if platform.system() != "Linux" or platform.machine().lower() not in {"x86_64", "amd64"}:
        raise RuntimeError("Automatic runtime download requires Linux x86_64; provide --godot on other hosts.")
    destination.mkdir(parents=True, exist_ok=True)
    archive = destination / f"{GODOT_BINARY}.zip"
    digest = hashlib.sha512()
    started = time.monotonic()
    with urllib.request.urlopen(GODOT_URL, timeout=30) as response, archive.open("wb") as output:
        while chunk := response.read(1024 * 1024):
            output.write(chunk)
            digest.update(chunk)
            if time.monotonic() - started > 180:
                raise TimeoutError("Godot download exceeded 180 seconds")
    if digest.hexdigest() != GODOT_SHA512:
        raise RuntimeError("Official Godot archive SHA512 mismatch; refusing to execute it.")
    binary = destination / GODOT_BINARY
    # Extract only the known file, with no archive-controlled filesystem paths.
    with zipfile.ZipFile(archive) as package:
        binary.write_bytes(package.read(GODOT_BINARY))
    binary.chmod(0o755)
    return binary


def isolate_project(project: Path, name: str) -> None:
    config = project / "project.godot"
    text = config.read_text(encoding="utf-8")
    if "[application]" not in text:
        raise RuntimeError("project.godot is missing its application section")
    text = re.sub(r"(?m)^config/(?:use_custom_user_dir|custom_user_dir_name)=.*\n?", "", text)
    text = text.replace(
        "[application]", f'[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="pixel-partner-qa-{name}"', 1,
    )
    config.write_text(text, encoding="utf-8")


def isolated_env(root: Path) -> dict[str, str]:
    env = os.environ.copy()
    folders = [("XDG_DATA_HOME", "data"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache")]
    if os.name == "nt":
        folders.extend([("APPDATA", "data"), ("LOCALAPPDATA", "cache")])
    for variable, folder in folders:
        directory = root / folder
        directory.mkdir(parents=True, exist_ok=True)
        env[variable] = str(directory)
    return env


def prepare_project(repo: Path, project: Path, tests: list[str]) -> None:
    # Exclude stale imports and the different, obsolete game/qa versions. Canonical tests
    # always come from repo/qa, then live inside the temporary project's res://qa/.
    shutil.copytree(repo / "game", project, ignore=shutil.ignore_patterns(".godot", "export_templates", "qa"))
    (project / "qa").mkdir()
    for name in tests:
        shutil.copy2(repo / "qa" / f"{name}.gd", project / "qa" / f"{name}.gd")
        for support in TEST_SUPPORT.get(name, []):
            shutil.copy2(repo / "qa" / support, project / "qa" / support)
    isolate_project(project, "import")


def run_save_recovery_restart(binary: Path, project: Path, case: Path, logs: Path, timeout: float) -> dict:
    """Keep save files between real processes, without an eager State autoload consuming them."""
    name = "save_recovery_restart_test"
    stages = []
    restart_phases = ("prepare", "blocked_restart_and_write_failure", "restart_while_write_blocked", "retry_restart", "steady_reload")
    fixtures = {
        "valid": restart_phases,
        "needs_sanitizing": restart_phases,
        "corrupt_primary_write_ok": ("recover_immediately", "steady_reload"),
        "copy_guards": ("copy_guards",),
        "archive_name_collisions": ("archive_name_collisions",),
    }
    for fixture, phases in fixtures.items():
        fixture_root = case / fixture
        target = fixture_root / "game"
        shutil.copytree(project, target)
        isolate_project(target, f"{name}-{fixture}")
        config = target / "project.godot"
        text, count = re.subn(r'(?m)^State="\*res://scripts/state\.gd"\n?', "", config.read_text(encoding="utf-8"))
        if count != 1:
            raise RuntimeError("Recovery restart fixture requires exactly one production State autoload")
        config.write_text(text, encoding="utf-8")
        env = isolated_env(fixture_root / "user")
        for phase in phases:
            result = run_process(
                [str(binary), "--headless", "--path", str(target), "--script", f"res://qa/{name}.gd", "--", fixture, phase],
                target, env, timeout, logs / f"{name}-{fixture}-{phase}.log",
            )
            errors = failures(result, f"{TESTS[name]} {fixture} {phase}")
            stages.append({"fixture": fixture, "phase": phase, "exit_code": result.returncode, "timed_out": result.timed_out, "passed": not errors, "errors": errors})
            if errors:
                print(result.output, flush=True)
                # Later phases require the prior phase's on-disk fixture to be valid.
                break
    return {"name": name, "passed": all(stage["passed"] for stage in stages), "stages": stages}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, help="Explicit existing official Godot 4.4.1 runtime")
    parser.add_argument("--log-dir", type=Path, required=True)
    parser.add_argument("--test", action="append", choices=TESTS, help="Run a named test (repeatable); default: all")
    parser.add_argument("--timeout", type=float, help="Override the default wall-clock budget for each test")
    parser.add_argument("--import-timeout", type=float, default=120)
    args = parser.parse_args()
    if (args.timeout is not None and args.timeout <= 0) or args.import_timeout <= 0:
        parser.error("timeouts must be positive")
    repo = Path(__file__).resolve().parents[1]
    logs = args.log_dir.resolve()
    logs.mkdir(parents=True, exist_ok=True)
    selected = list(dict.fromkeys(args.test or TESTS))
    summary: dict = {"godot_version": GODOT_VERSION, "tests": [], "passed": False}
    try:
        with tempfile.TemporaryDirectory(prefix="pixel-partner-godot-qa-") as scratch:
            work = Path(scratch)
            binary = args.godot.resolve() if args.godot else download_runtime(work / "runtime")
            version = run_process([str(binary), "--version"], work, isolated_env(work / "version-user"), 15, logs / "version.log")
            if failures(version) or version.output.strip() != GODOT_VERSION:
                raise RuntimeError(f"Expected {GODOT_VERSION}; got {version.output.strip()!r}")
            project = work / "prepared-project"
            prepare_project(repo, project, selected)
            imported = run_process(
                [str(binary), "--headless", "--editor", "--path", str(project), "--import"],
                project, isolated_env(work / "import-user"), args.import_timeout, logs / "editor-import.log",
            )
            errors = failures(imported)
            summary["import"] = {"exit_code": imported.returncode, "timed_out": imported.timed_out, "errors": errors}
            if errors:
                raise RuntimeError("Godot import failed: " + "; ".join(errors))
            for name in selected:
                timeout = args.timeout if args.timeout is not None else TEST_TIMEOUTS.get(name, DEFAULT_TEST_TIMEOUT)
                # Reuse verified import/class/font caches, but never share mutable saves.
                case = work / name
                if name == "save_recovery_restart_test":
                    result = run_save_recovery_restart(binary, project, case, logs, timeout)
                    summary["tests"].append(result)
                    print(f"{'PASS' if result['passed'] else 'FAIL'} {name}", flush=True)
                    continue
                target = case / "game"
                shutil.copytree(project, target)
                isolate_project(target, name)
                result = run_process(
                    [str(binary), "--headless", "--path", str(target), "--script", f"res://qa/{name}.gd"],
                    target, isolated_env(case / "user"), timeout, logs / f"{name}.log",
                )
                errors = failures(result, TESTS[name], corrupt_save_test=(name == "save_hardening_test"))
                summary["tests"].append({"name": name, "exit_code": result.returncode, "timed_out": result.timed_out, "passed": not errors, "errors": errors})
                print(f"{'FAIL' if errors else 'PASS'} {name}", flush=True)
                if errors:
                    print(result.output, flush=True)
                    for error in errors:
                        print(f"  {error}", flush=True)
            summary["passed"] = all(test["passed"] for test in summary["tests"])
    except (OSError, RuntimeError, ValueError, zipfile.BadZipFile) as error:
        summary["error"] = str(error)
        print(f"Godot gate failed: {error}", flush=True)
    finally:
        (logs / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return 0 if summary["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
