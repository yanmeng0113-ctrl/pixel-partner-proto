"""Real-template ABI regressions; no browser or instantiated Godot runtime."""
from pathlib import Path
import subprocess
import tempfile
import unittest
import zipfile


ROOT = Path(__file__).resolve().parents[1]
CHECKER = ROOT / "qa/check-web-runtime-bridge.cjs"


class WebRuntimeBridgeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.runtime_scratch = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.runtime_scratch.cleanup)
        cls.runtimes = {}
        for kind in ("megalean", "ultralean"):
            directory = Path(cls.runtime_scratch.name) / kind
            directory.mkdir()
            with zipfile.ZipFile(ROOT / f"game/export_templates/web_release_nothreads_{kind}.zip") as package:
                for suffix in ("js", "wasm"):
                    (directory / f"index.{suffix}").write_bytes(package.read(f"godot.{suffix}"))
            cls.runtimes[kind] = directory

    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory()
        self.addCleanup(self.scratch.cleanup)
        self.project = Path(self.scratch.name) / "game"
        self.project.mkdir()

    def check(self, source, kind="megalean", directory=None):
        (self.project / "entry.gd").write_text(source, encoding="utf-8")
        return subprocess.run(
            ["node", str(CHECKER), str(self.project), str(directory or self.runtimes[kind])],
            capture_output=True, text=True, timeout=30,
        )

    def test_legacy_upload_calls_fail_with_actual_megalean_runtime(self):
        result = self.check('var cb = JavaScriptBridge.create_callback(on_photo)\nvar win = JavaScriptBridge.get_interface("window")\n')
        self.assertEqual(result.returncode, 1)
        self.assertIn("entry.gd:1 JavaScriptBridge.create_callback", result.stderr)
        self.assertIn("index.wasm does not import env.godot_js_wrapper_create_cb", result.stderr)
        self.assertIn("index.js has no implemented wasmImports binding for godot_js_wrapper_interface_get", result.stderr)

    def test_same_legacy_calls_are_supported_by_actual_ultralean_runtime(self):
        result = self.check('JavaScriptBridge.create_callback(on_photo)\nJavaScriptBridge.get_interface("window")\n', "ultralean")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_eval_mailbox_and_download_work_with_megalean_runtime(self):
        result = self.check('JavaScriptBridge.eval("window.photo_event", true)\nJavaScriptBridge.download_buffer(bytes, "save.json")\n')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('"methods":["download_buffer","eval"]', result.stdout)

    def test_js_mismatch_is_rejected_even_when_wasm_has_required_import(self):
        directory = Path(self.scratch.name) / "mismatched"
        directory.mkdir()
        (directory / "index.wasm").write_bytes((self.runtimes["ultralean"] / "index.wasm").read_bytes())
        (directory / "index.js").write_bytes((self.runtimes["megalean"] / "index.js").read_bytes())
        result = self.check('JavaScriptBridge.get_interface("window")\n', directory=directory)
        self.assertEqual(result.returncode, 1)
        self.assertNotIn("index.wasm does not import", result.stderr)
        self.assertIn("index.js has no implemented", result.stderr)

    def test_comments_and_inline_js_strings_do_not_invent_bridge_calls(self):
        result = self.check('''# JavaScriptBridge.get_interface("window")
var documentation = "JavaScriptBridge.create_callback(fn)"
JavaScriptBridge.eval("""
window.message = "JavaScriptBridge.get_interface('window')";
""", true)
''')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('"methods":["eval"]', result.stdout)


if __name__ == "__main__":
    unittest.main()
