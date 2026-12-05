"""Regression tests for the gate itself: a printed PASS must not hide runtime failure."""
import importlib.util
import os
from pathlib import Path
import sys
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location("godot_runner", Path(__file__).with_name("run_godot_tests.py"))
runner = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = runner
SPEC.loader.exec_module(runner)


class GodotRunnerTests(unittest.TestCase):
    def test_exit_zero_and_pass_do_not_hide_script_error(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            result = runner.run_process(
                [sys.executable, "-c", "print('SCRIPT ERROR: invalid property'); print('SAMPLE_CAPTURE_FLOW_PASS')"],
                root, os.environ.copy(), 5, root / "fake-green.log",
            )
            self.assertEqual(result.returncode, 0)
            self.assertTrue(runner.failures(result, "SAMPLE_CAPTURE_FLOW_PASS"))

    def test_timeout_even_after_pass_fails(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            result = runner.run_process(
                [sys.executable, "-u", "-c", "import time; print('SAMPLE_CAPTURE_FLOW_PASS'); time.sleep(10)"],
                root, os.environ.copy(), 0.2, root / "timeout.log",
            )
            self.assertTrue(result.timed_out)
            self.assertIn("process timed out", runner.failures(result, "SAMPLE_CAPTURE_FLOW_PASS"))

    def test_nonzero_missing_marker_and_parse_errors_fail(self):
        cases = [runner.Result(1, "PASS"), runner.Result(0, ""), runner.Result(0, "Parse Error: bad code\nPASS")]
        for result in cases:
            with self.subTest(result=result):
                self.assertTrue(runner.failures(result, "PASS"))

    def test_corrupt_data_json_allowance_is_narrow(self):
        good = runner.EXPECTED_CORRUPT_JSON + "\nPASS corrupt_backup\nSAVE_HARDENING_PASS\n"
        self.assertFalse(runner.failures(runner.Result(0, good), "SAVE_HARDENING_PASS", corrupt_save_test=True))
        self.assertTrue(runner.failures(runner.Result(0, good), "SAVE_HARDENING_PASS"))
        for extra in [runner.EXPECTED_CORRUPT_JSON, "SCRIPT ERROR: unexpected", "ERROR: another error"]:
            with self.subTest(extra=extra):
                self.assertTrue(runner.failures(runner.Result(0, good + extra), "SAVE_HARDENING_PASS", corrupt_save_test=True))

    def test_damaged_image_allowance_requires_case_markers_and_exact_counts(self):
        good = "\n".join((*runner.EXPECTED_DAMAGED_JPEG, "PASS import_rejects_damaged_jpeg", "STATE_EDGE_CASES_PASS"))
        result = runner.Result(0, good)
        self.assertFalse(runner.failures(result, "STATE_EDGE_CASES_PASS", damaged_image_test=True))
        self.assertTrue(runner.failures(result, "STATE_EDGE_CASES_PASS"))
        self.assertTrue(runner.failures(result, "OTHER_PASS", damaged_image_test=True))
        missing_case = good.replace("PASS import_rejects_damaged_jpeg", "")
        self.assertTrue(runner.failures(runner.Result(0, missing_case), "STATE_EDGE_CASES_PASS", damaged_image_test=True))
        for extra in [*runner.EXPECTED_DAMAGED_JPEG, "SCRIPT ERROR: unexpected", "ERROR: another error"]:
            with self.subTest(extra=extra):
                self.assertTrue(runner.failures(runner.Result(0, good + "\n" + extra), "STATE_EDGE_CASES_PASS", damaged_image_test=True))

    def test_canonical_qa_and_isolated_project_do_not_change_source(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            game = root / "repo/game"
            (game / "qa").mkdir(parents=True)
            (root / "repo/qa").mkdir()
            original = '[application]\nconfig/name="ActualGame"\n'
            (game / "project.godot").write_text(original)
            (game / "qa/example.gd").write_text("wrong obsolete fixture")
            (root / "repo/qa/example.gd").write_text("canonical fixture")
            target = root / "copy"
            runner.prepare_project(root / "repo", target, ["example"])
            self.assertEqual((target / "qa/example.gd").read_text(), "canonical fixture")
            self.assertIn("config/use_custom_user_dir=true", (target / "project.godot").read_text())
            self.assertEqual((game / "project.godot").read_text(), original)


if __name__ == "__main__":
    unittest.main()
