"""Release guards: a green source test cannot authorize an old or changed Web package."""
import json
from pathlib import Path
import tempfile
import subprocess
import unittest

import web_build


class WebBuildTests(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory()
        self.addCleanup(self.scratch.cleanup)
        self.web = Path(self.scratch.name)
        self.source = "a" * 40
        self.tree = "b" * 40
        for name, value in {"index.js": b"engine", "index.wasm": b"wasm", "index.pck": b"pack"}.items():
            (self.web / name).write_bytes(value)
        self.write_html({"index.wasm": 4, "index.pck": 4})
        self.info = {
            "schema_version": 1, "source_sha": self.source, "source_tree": self.tree,
            "engine_version": web_build.GODOT_VERSION, "template_sha256": "c" * 64,
            "files": web_build.artifact_files(self.web),
        }
        self.write_manifest()

    def write_html(self, sizes):
        (self.web / "index.html").write_text("const GODOT_CONFIG = " + json.dumps({"fileSizes": sizes}) + ";")

    def write_manifest(self):
        (self.web / "build-info.json").write_text(json.dumps(self.info))

    def test_exact_artifact_and_commit_pass(self):
        self.assertEqual(web_build.verify(self.web, self.source, self.tree)["source_sha"], self.source)

    def test_idbfs_rejects_unknown_or_ambiguous_template(self):
        for code in ("", web_build.IDBFS_HOOK * 2):
            with self.assertRaisesRegex(ValueError, "Unexpected Godot IDBFS"):
                web_build.harden_idbfs(code)

    def test_idbfs_transaction_modes_and_atomic_failure(self):
        script = """
        const assert = require('node:assert/strict');
        function sync(db, dst, callback) {
            var IDBFS = {DB_STORE_NAME: 'FILE_DATA'}, errored = false;
            """ + web_build.harden_idbfs(web_build.IDBFS_HOOK) + """
            return done;
        }
        function run(type, failure) {
            const calls = [], errors = [];
            let aborts = 0;
            const db = {transaction(stores, mode, options) {
                assert.deepEqual(stores, ['FILE_DATA']);
                calls.push([mode, options?.durability]);
                if (options && failure) throw failure;
                return {objectStore() {}, abort() { aborts++; }};
            }};
            const done = sync(db, {type}, err => {errors.push(err);});
            if (done) { done(); done('photo'); done('again'); }
            return {calls, errors, aborts};
        }
        assert.deepEqual(run('local').calls, [['readonly', undefined]]);
        assert.deepEqual(run('remote'), {
            calls: [['readwrite', 'strict']], errors: ['photo'], aborts: 1
        });
        assert.deepEqual(run('remote', new TypeError()).calls,
            [['readwrite', 'strict'], ['readwrite', undefined]]);
        const denied = new Error('denied');
        assert.deepEqual(run('remote', denied), {
            calls: [['readwrite', 'strict']], errors: [denied], aborts: 0
        });
        """
        subprocess.run(["node", "-e", script], check=True)

    def test_segment_round_trip_and_damage_detection(self):
        js = self.web / "index.js"
        js.write_text(web_build.LOAD_HOOK + " return fetch(file); }" + web_build.IDBFS_HOOK)
        html = self.web / "index.html"
        html.write_text('<script>const earlyBlocks = [];</script><script src="index.js"></script>\n' + html.read_text())
        web_build.add_segment_loader(self.web)
        self.info["files"] = web_build.artifact_files(self.web)
        self.write_manifest()
        web_build.verify(self.web, self.source, self.tree)
        built = html.read_text()
        self.assertLess(built.index('const earlyBlocks = ["'), built.index('src="index.js?v='))
        html.write_text(built.replace("const earlyBlocks", "const staleBlocks"))
        with self.assertRaisesRegex(ValueError, "stale early engine blocks"):
            web_build.verify_segments(self.web)
        html.write_text(built)
        piece = next((self.web / "small").iterdir())
        original = piece.read_bytes()
        piece.write_bytes(b"broken")
        with self.assertRaisesRegex(ValueError, "corrupt recovery segment"):
            web_build.verify_segments(self.web)
        piece.write_bytes(original)
        part = next((self.web / "parts").iterdir())
        part.write_bytes(b"broken")
        with self.assertRaisesRegex(ValueError, "Corrupt asset segment"):
            web_build.verify_segments(self.web)

    def test_segment_loader_rejects_an_unknown_template(self):
        with self.assertRaisesRegex(ValueError, "Unexpected Godot"):
            web_build.add_segment_loader(self.web)

    def test_build_rejects_uncommitted_game_changes_before_exporting_old_head(self):
        repo = self.web / "repo"
        game = repo / "game"
        game.mkdir(parents=True)
        source = game / "example.gd"
        source.write_text("committed version")
        commands = [
            ["init", "-q"], ["add", "game"],
            ["-c", "user.name=QA", "-c", "user.email=qa@example.invalid", "commit", "-qm", "fixture"],
        ]
        for command in commands:
            subprocess.run(["git", "-C", str(repo), *command], check=True, capture_output=True)
        source.write_text("tested working-tree change")
        with self.assertRaisesRegex(ValueError, "Commit game/ changes"):
            web_build.build(repo, self.web / "build", self.web / "logs", None)
        source.write_text("committed version")
        (game / "new.gd").write_text("untested untracked source")
        with self.assertRaisesRegex(ValueError, "Commit game/ changes"):
            web_build.build(repo, self.web / "build", self.web / "logs", None)
        self.assertFalse((self.web / "build").exists())

    def test_wrong_commit_or_tree_fails(self):
        with self.assertRaises(ValueError):
            web_build.verify(self.web, "d" * 40)
        with self.assertRaises(ValueError):
            web_build.verify(self.web, self.source, "e" * 40)

    def test_changed_bytes_and_extra_files_fail(self):
        (self.web / "index.pck").write_bytes(b"other package")
        with self.assertRaises(ValueError):
            web_build.verify(self.web, self.source)
        (self.web / "index.pck").write_bytes(b"pack")
        (self.web / "old.js").write_text("old")
        with self.assertRaises(ValueError):
            web_build.verify(self.web, self.source)

    def test_missing_core_file_fails(self):
        (self.web / "index.wasm").unlink()
        with self.assertRaises(ValueError):
            web_build.verify(self.web, self.source)

    def test_html_sizes_must_match_even_if_manifest_hashes_match(self):
        self.write_html({"index.wasm": 99, "index.pck": 4})
        self.info["files"] = web_build.artifact_files(self.web)
        self.write_manifest()
        with self.assertRaises(ValueError):
            web_build.verify(self.web, self.source)

    def test_nested_manifest_is_not_ignored(self):
        (self.web / "extra").mkdir()
        (self.web / "extra/build-info.json").write_text("{}")
        with self.assertRaises(ValueError):
            web_build.verify(self.web, self.source)

    def test_symlinks_fail(self):
        link = self.web / "linked.js"
        try:
            link.symlink_to(self.web / "index.js")
        except OSError as error:
            if getattr(error, "winerror", None) == 1314:
                self.skipTest("Windows account lacks symlink creation privilege")
            raise
        with self.assertRaises(ValueError):
            web_build.verify(self.web, self.source)

    def test_oversized_assets_fail(self):
        with (self.web / "index.wasm").open("wb") as output:
            output.truncate(web_build.MAX_FILE + 1)
        with self.assertRaises(ValueError):
            web_build.verify(self.web, self.source)


if __name__ == "__main__":
    unittest.main()
