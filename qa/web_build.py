#!/usr/bin/env python3
"""Build the checked-out commit and verify the exact Web artifact before release.

Only committed game files are exported, from a fresh git archive. The build
uses the official Godot export templates (downloaded from the pinned official
release and SHA512-verified, never stored in the repo) and is published only
to GitHub Pages; an old Release ZIP is never substituted for the commit
tested by this workflow.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import gzip
import hashlib
import json
from pathlib import Path
import platform
import re
import subprocess
import tarfile
import tempfile
import time
import urllib.request
import zipfile

from run_godot_tests import GODOT_VERSION, download_runtime, failures, isolated_env, run_process

REQUIRED = {"index.html", "index.js", "index.wasm", "index.pck"}
# Official Godot 4.4.1 export templates, downloaded at build time (the repo
# never stores template binaries). Only the Web nothreads template is taken
# from the package and installed into the isolated Godot data directory.
TEMPLATES_FILE = "Godot_v4.4.1-stable_export_templates.tpz"
TEMPLATES_URL = f"https://github.com/godotengine/godot/releases/download/4.4.1-stable/{TEMPLATES_FILE}"
# Official 4.4.1-stable/SHA512-SUMS.txt. Pin the checksum rather than trusting a fresh download of it.
TEMPLATES_SHA512 = (
    "8f461c7d6e91a0fbabfc95b1e4ca70ff1732c6f2920956a16b086ec2a85b5f7e"
    "238baf4dbce60dcc5630fae3bcb9a1fa2ae2027b92cb495c02d082705715e441"
)
TEMPLATE_MEMBER = "templates/web_nothreads_release.zip"
TEMPLATE_VERSION_MEMBER = "templates/version.txt"
TEMPLATE_LABEL = f"official {TEMPLATES_FILE}: {TEMPLATE_MEMBER}"
TEMPLATES_DIR_NAME = "4.4.1.stable"
# GitHub Pages is the only publishing target: its single-file limit is 100 MiB.
# The official template's index.wasm (~41.7 MiB) exceeds Cloudflare Pages'
# 25 MiB single-file limit, so the pages.dev deployment stays frozen at the
# last megalean build and is no longer updated.
MAX_FILE = 100 * 1024 * 1024
MAX_PCK = 15 * 1024 * 1024
PART_SIZE = 1024 * 1024
SMALL_SIZE = 256 * 1024
LOAD_HOOK = "function loadFetch(file, tracker, fileSize, raw) {"
EARLY_HOOK = "const earlyBlocks = [];"
# Only change the pinned Godot 4.4.1 IDBFS reconciliation transaction. Other
# databases on the page must keep their normal transaction semantics.
IDBFS_HOOK = (
    'var transaction=db.transaction([IDBFS.DB_STORE_NAME],"readwrite");'
    'var store=transaction.objectStore(IDBFS.DB_STORE_NAME);'
    'function done(err){if(err&&!errored){errored=true;return callback(err)}}'
)
IDBFS_COMMIT = """
var transaction, stores = [IDBFS.DB_STORE_NAME];
try {
    if (dst.type === "local") {
        transaction = db.transaction(stores, "readonly");
    } else {
        try {
            transaction = db.transaction(stores, "readwrite", {durability: "strict"});
        } catch (error) {
            if (!(error instanceof TypeError)) throw error;
            transaction = db.transaction(stores, "readwrite");
        }
    }
} catch (error) {
    return callback(error);
}
var store = transaction.objectStore(IDBFS.DB_STORE_NAME);
function done(err) {
    if (!err || errored) return;
    errored = true;
    // The template prevents the default request error action. Explicitly
    // abort so a failed photo put cannot commit the rest of the batch.
    try { transaction.abort(); } catch (_) { /* already inactive */ }
    return callback(err);
}
"""


def harden_idbfs(engine: str) -> str:
    if engine.count(IDBFS_HOOK) != 1:
        raise ValueError("Unexpected Godot IDBFS reconciliation code")
    return engine.replace(IDBFS_HOOK, IDBFS_COMMIT)


def early_blocks(manifest: dict) -> str:
    return "const earlyBlocks = " + json.dumps(manifest["index.wasm"]["parts"][:3]) + ";"


def add_segment_loader(web: Path) -> None:
    """Keep the stock files for fallback. Publish content-addressed gzip segments."""
    js = web / "index.js"
    engine = js.read_text(encoding="utf-8")
    html = web / "index.html"
    page = html.read_text(encoding="utf-8")
    if engine.count(LOAD_HOOK) != 1 or page.count('src="index.js"') != 1 or page.count(EARLY_HOOK) != 1:
        raise ValueError("Unexpected Godot Web preloader or script tag")
    engine = harden_idbfs(engine)
    parts = web / "parts"
    parts.mkdir()
    small = web / "small"
    small.mkdir()
    manifest = {}
    for name in ("index.wasm", "index.pck"):
        data = (web / name).read_bytes()
        compressed = gzip.compress(data, compresslevel=9, mtime=0)
        hashes = []
        for start in range(0, len(compressed), PART_SIZE):
            block = compressed[start:start + PART_SIZE]
            key = hashlib.sha256(block).hexdigest()
            (parts / f"{key}.bin").write_bytes(block)
            for i, offset in enumerate(range(0, len(block), SMALL_SIZE)):
                (small / f"{key}-{i}.bin").write_bytes(block[offset:offset + SMALL_SIZE])
            hashes.append(key)
        manifest[name] = {"bytes": len(compressed), "parts": hashes,
                          "partSize": PART_SIZE, "smallSize": SMALL_SIZE}
    loader = Path(__file__).with_name("web_segments.js").read_text(encoding="utf-8")
    wrapper = loader + "\nconst loadSegments = makeSegmentLoader(" + json.dumps(manifest) + ");\n" + """
    function loadFetch(file, tracker, fileSize, raw) {
        const progress = tracker[file] = { total: fileSize || 0, loaded: 0, done: false };
        return loadSegments(file, progress, raw, () => loadWhole(file, tracker, fileSize, raw));
    }
    function loadWhole(file, tracker, fileSize, raw) {"""
    js.write_text(engine.replace(LOAD_HOOK, wrapper), encoding="utf-8", newline="\n")
    page = page.replace(EARLY_HOOK, early_blocks(manifest))
    page = page.replace('src="index.js"', f'src="index.js?v={sha256(js)}"')
    html.write_text(page, encoding="utf-8", newline="\n")
    verify_segments(web)


def verify_segments(web: Path) -> None:
    js = web / "index.js"
    engine = js.read_text(encoding="utf-8")
    if engine.count(IDBFS_COMMIT) != 1:
        raise ValueError("Missing IDBFS commit protection")
    match = re.search(r"const loadSegments = makeSegmentLoader\((\{.*\})\);", engine)
    page = (web / "index.html").read_text(encoding="utf-8")
    if not match or f'src="index.js?v={sha256(js)}"' not in page:
        raise ValueError("Missing or stale segment loader")
    manifest = json.loads(match.group(1))
    if page.count(early_blocks(manifest)) != 1:
        raise ValueError("Missing or stale early engine blocks")
    for name in ("index.wasm", "index.pck"):
        blocks = []
        if (manifest[name].get("partSize"), manifest[name].get("smallSize")) != (PART_SIZE, SMALL_SIZE):
            raise ValueError("Unexpected asset segment sizes")
        for key in manifest[name]["parts"]:
            if not re.fullmatch("[0-9a-f]{64}", key):
                raise ValueError("Invalid segment name")
            block = (web / "parts" / f"{key}.bin").read_bytes()
            if not 0 < len(block) <= PART_SIZE or hashlib.sha256(block).hexdigest() != key:
                raise ValueError("Corrupt asset segment")
            for i, offset in enumerate(range(0, len(block), SMALL_SIZE)):
                piece = web / "small" / f"{key}-{i}.bin"
                if not piece.is_file() or piece.read_bytes() != block[offset:offset + SMALL_SIZE]:
                    raise ValueError("Missing or corrupt recovery segment")
            blocks.append(block)
        zipped = b"".join(blocks)
        if len(zipped) != manifest[name]["bytes"] or gzip.decompress(zipped) != (web / name).read_bytes():
            raise ValueError("Segmented asset differs from Godot export")


def sha256(path: Path) -> str:
    with path.open("rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


def download_templates(scratch: Path, templates_dir: Path) -> Path:
    """Download the pinned official export-templates package into scratch and
    extract only the Web nothreads template into templates_dir (the isolated
    Godot data directory). Return the extracted template zip path."""
    if platform.system() != "Linux" or platform.machine().lower() not in {"x86_64", "amd64"}:
        raise RuntimeError("Automatic template download requires Linux x86_64.")
    archive = scratch / TEMPLATES_FILE
    digest = hashlib.sha512()
    started = time.monotonic()
    with urllib.request.urlopen(TEMPLATES_URL, timeout=60) as response, archive.open("wb") as output:
        while chunk := response.read(4 * 1024 * 1024):
            output.write(chunk)
            digest.update(chunk)
            if time.monotonic() - started > 1200:
                raise TimeoutError("Export templates download exceeded 1200 seconds")
    if digest.hexdigest() != TEMPLATES_SHA512:
        raise RuntimeError("Official export templates SHA512 mismatch; refusing to use them")
    templates_dir.mkdir(parents=True, exist_ok=True)
    # Extract only the two known members, with no archive-controlled filesystem paths.
    with zipfile.ZipFile(archive) as package:
        for member, name in ((TEMPLATE_MEMBER, "web_nothreads_release.zip"), (TEMPLATE_VERSION_MEMBER, "version.txt")):
            (templates_dir / name).write_bytes(package.read(member))
    return templates_dir / "web_nothreads_release.zip"


def artifact_files(directory: Path) -> dict[str, dict]:
    result = {}
    for path in sorted(directory.rglob("*")):
        if path.is_symlink():
            raise ValueError(f"Artifact may not contain symlinks: {path}")
        if not path.is_file() or path == directory / "build-info.json":
            continue
        name = path.relative_to(directory).as_posix()
        size = path.stat().st_size
        limit = MAX_PCK if name == "index.pck" else MAX_FILE
        if size > limit:
            raise ValueError(f"{name} exceeds artifact size limit: {size} > {limit}")
        result[name] = {"bytes": size, "sha256": sha256(path)}
    if not REQUIRED.issubset(result) or any(result[name]["bytes"] == 0 for name in REQUIRED):
        raise ValueError("Web artifact is missing a non-empty HTML, JS, WASM or PCK file")
    return result


def verify(directory: Path, expected_source: str, expected_tree: str | None = None) -> dict:
    if not re.fullmatch(r"[0-9a-f]{40}", expected_source):
        raise ValueError("Expected source must be a full commit SHA")
    info_path = directory / "build-info.json"
    if info_path.is_symlink():
        raise ValueError("build-info.json may not be a symlink")
    info = json.loads(info_path.read_text(encoding="utf-8"))
    if not isinstance(info, dict):
        raise ValueError("Build manifest must be an object")
    if info.get("schema_version") != 1 or info.get("source_sha") != expected_source:
        raise ValueError("Build source SHA does not match the approved commit")
    if expected_tree and info.get("source_tree") != expected_tree:
        raise ValueError("Build source tree does not match the approved tree")
    if info.get("engine_version") != GODOT_VERSION:
        raise ValueError("Build engine version is not the pinned Godot runtime")
    if not re.fullmatch(r"[0-9a-f]{40}", info.get("source_tree", "")):
        raise ValueError("Build source tree is missing")
    if not re.fullmatch(r"[0-9a-f]{64}", info.get("template_sha256", "")):
        raise ValueError("Build template fingerprint is missing")
    actual = artifact_files(directory)
    if actual != info.get("files"):
        raise ValueError("Artifact bytes/file list differ from build-info.json")
    if (directory / "parts").exists():
        verify_segments(directory)
    html = (directory / "index.html").read_text(encoding="utf-8")
    config_match = re.search(r"(?:const|var) GODOT_CONFIG\s*=\s*(\{[^;]+\});", html)
    if not config_match:
        raise ValueError("Exported HTML has no GODOT_CONFIG")
    sizes = json.loads(config_match.group(1)).get("fileSizes", {})
    for name in ("index.wasm", "index.pck"):
        if sizes.get(name) != actual[name]["bytes"]:
            raise ValueError(f"Exported HTML declares the wrong size for {name}")
    return info


def git(repo: Path, *args: str) -> str:
    return subprocess.check_output(["git", "-C", str(repo), *args], text=True).strip()


def build(repo: Path, output: Path, log_dir: Path, godot: Path | None) -> dict:
    source = git(repo, "rev-parse", "HEAD")
    tree = git(repo, "rev-parse", "HEAD^{tree}")
    if git(repo, "status", "--porcelain", "--untracked-files=all", "--", "game"):
        raise ValueError("Commit game/ changes before building; working-tree tests must not release an older HEAD")
    if output.exists() and any(output.iterdir()):
        raise ValueError("Output directory must be empty; use a fresh path")
    output.mkdir(parents=True, exist_ok=True)
    log_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="pixel-partner-web-build-") as temporary:
        work = Path(temporary)
        archive = work / "source.tar"
        subprocess.run(
            ["git", "-C", str(repo), "archive", "--format=tar", "--output", str(archive), source, "game"],
            check=True,
        )
        with tarfile.open(archive) as package:
            for member in package.getmembers():
                if not (member.isfile() or member.isdir()) or not (member.name == "game" or member.name.startswith("game/")):
                    raise ValueError("Unexpected entry in game source archive")
            package.extractall(work, filter="data")
        project = work / "game"
        binary = godot.resolve() if godot else download_runtime(work / "runtime")
        env = isolated_env(work / "user")
        # The export preset names no custom template, so Godot uses the
        # installed official templates. Install the pinned official Web
        # template into the isolated data directory; the package itself is
        # downloaded to a scratch directory beside the output (it is ~1.2 GB
        # and must not land in the possibly small system temp filesystem).
        templates_dir = Path(env["XDG_DATA_HOME"]) / "godot" / "export_templates" / TEMPLATES_DIR_NAME
        with tempfile.TemporaryDirectory(prefix="pixel-partner-templates-", dir=output.parent) as template_scratch:
            template_hash = sha256(download_templates(Path(template_scratch), templates_dir))
        version = run_process([str(binary), "--version"], work, env, 15, log_dir / "version.log")
        if failures(version) or version.output.strip() != GODOT_VERSION:
            raise ValueError("Web build requires the pinned official Godot 4.4.1 runtime")
        web = output / "web"
        web.mkdir()
        commands = [
            ("import", [str(binary), "--headless", "--editor", "--path", str(project), "--import"], 180),
            ("export", [str(binary), "--headless", "--path", str(project), "--export-release", "Web", str(web / "index.html")], 180),
        ]
        for name, command, timeout in commands:
            result = run_process(command, project, env, timeout, log_dir / f"{name}.log")
            errors = failures(result)
            if errors:
                raise ValueError(f"Godot {name} failed: " + "; ".join(errors))
        add_segment_loader(web)
        # Native Godot and DOM stubs do not exercise the exported Web
        # template's bridge ABI. Check the archived scripts against these
        # exact JS/WASM bytes before a package can be stamped, uploaded or deployed.
        bridge = subprocess.run(
            ["node", str(repo / "qa/check-web-runtime-bridge.cjs"), str(project), str(web)],
            capture_output=True, text=True, timeout=30,
        )
        (log_dir / "web-runtime-bridge.log").write_text(bridge.stdout + bridge.stderr, encoding="utf-8")
        if bridge.returncode:
            raise ValueError("Exported Web JavaScriptBridge ABI failed: " + (bridge.stderr or bridge.stdout).strip())
        # Exercise the exported pack from an empty directory: original JPGs
        # must not leak in from the source checkout and hide resource remaps.
        pack_runtime = work / "pack-runtime"
        pack_runtime.mkdir()
        result = run_process(
            [str(binary), "--headless", "--path", str(pack_runtime), "--main-pack", str(web / "index.pck"),
             "--script", str(repo / "qa/exported_save_smoke.gd")],
            pack_runtime, isolated_env(work / "pack-user"), 60, log_dir / "exported-save-smoke.log",
        )
        errors = failures(result, "EXPORTED_SAVE_SMOKE_PASS")
        if errors:
            raise ValueError("Exported pack save/resource smoke failed: " + "; ".join(errors))
        checked = subprocess.run(
            ["node", str(repo / "qa/check-export-html.js"), str(web / "index.html")],
            capture_output=True, text=True, timeout=30,
        )
        (log_dir / "html-check.log").write_text(checked.stdout + checked.stderr, encoding="utf-8")
        if checked.returncode:
            raise ValueError("Exported HTML startup structure failed validation")
        info = {
            "schema_version": 1,
            "source_sha": source,
            "source_tree": tree,
            "engine_version": GODOT_VERSION,
            "template_path": TEMPLATE_LABEL,
            "template_sha256": template_hash,
            "built_at_utc": datetime.now(timezone.utc).isoformat(),
            "files": artifact_files(web),
        }
        (web / "build-info.json").write_text(json.dumps(info, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        verify(web, source, tree)
        bundle = output / "build.zip"
        with zipfile.ZipFile(bundle, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zipped:
            for path in sorted(web.rglob("*")):
                if path.is_file():
                    zipped.write(path, "web/" + path.relative_to(web).as_posix())
        receipt = {
            "source_sha": source, "source_tree": tree, "zip_sha256": sha256(bundle),
            "zip_bytes": bundle.stat().st_size, "build_info_sha256": sha256(web / "build-info.json"),
        }
        (output / "build-receipt.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
        return receipt


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    builder = modes.add_parser("build")
    builder.add_argument("--output", type=Path, required=True)
    builder.add_argument("--log-dir", type=Path, required=True)
    builder.add_argument("--godot", type=Path)
    checker = modes.add_parser("verify")
    checker.add_argument("--directory", type=Path, required=True)
    checker.add_argument("--expected-source", required=True)
    checker.add_argument("--expected-tree")
    args = parser.parse_args()
    try:
        if args.mode == "build":
            repo = Path(__file__).resolve().parents[1]
            receipt = build(repo, args.output.resolve(), args.log_dir.resolve(), args.godot)
            print(json.dumps(receipt, indent=2))
        else:
            info = verify(args.directory.resolve(), args.expected_source, args.expected_tree)
            print(f"WEB_BUILD_VERIFIED source={info['source_sha']} files={len(info['files'])}")
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError, tarfile.TarError, zipfile.BadZipFile) as error:
        print(f"WEB_BUILD_FAIL: {error}")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
