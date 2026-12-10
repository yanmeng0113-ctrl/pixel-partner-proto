"""Regression tests for the gate itself: a printed PASS must not hide runtime failure."""
import importlib.util
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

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

    def test_selected_transaction_test_copies_its_dynamic_helper(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            repo = root / "repo"
            (repo / "game").mkdir(parents=True)
            (repo / "qa").mkdir()
            (repo / "game/project.godot").write_text('[application]\nconfig/name="Fixture"\n')
            for name in ("save_transaction_test.gd", "save_transaction_main.gd"):
                (repo / "qa" / name).write_text(name)
            runner.prepare_project(repo, root / "copy", ["save_transaction_test"])
            self.assertEqual(
                (root / "copy/qa/save_transaction_main.gd").read_text(), "save_transaction_main.gd",
            )

    def test_restart_gate_keeps_user_files_between_processes_and_rejects_failed_phase(self):
        for fail_phase in (None, "blocked_restart_and_write_failure"):
            with self.subTest(fail_phase=fail_phase), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                project = root / "prepared"
                project.mkdir()
                original = '[application]\nconfig/name="Fixture"\n[autoload]\nState="*res://scripts/state.gd"\n'
                (project / "project.godot").write_text(original)
                calls = []

                def fake_process(command, cwd, env, timeout, log):
                    fixture, phase = command[-2:]
                    calls.append((fixture, phase, cwd, env["XDG_DATA_HOME"]))
                    marker = f"SAVE_RECOVERY_RESTART_PASS {fixture} {phase}"
                    output = marker + ("\nSCRIPT ERROR: fixture failed" if fixture == "valid" and phase == fail_phase else "")
                    return runner.Result(0, output)

                with patch.object(runner, "run_process", side_effect=fake_process), patch("builtins.print"):
                    result = runner.run_save_recovery_restart(Path("godot"), project, root / "case", root, 60)
                self.assertEqual(result["passed"], fail_phase is None)
                self.assertEqual((project / "project.godot").read_text(), original)
                for fixture in ("valid", "needs_sanitizing", "corrupt_primary_write_ok", "copy_guards", "archive_name_collisions"):
                    group = [call for call in calls if call[0] == fixture]
                    self.assertEqual(len({call[2] for call in group}), 1)
                    self.assertEqual(len({call[3] for call in group}), 1)
                    self.assertNotIn('State="', (group[0][2] / "project.godot").read_text())
                self.assertNotEqual(calls[0][3], calls[-1][3])
                if fail_phase:
                    self.assertNotIn(("valid", "retry_restart"), [(call[0], call[1]) for call in calls])
                    self.assertTrue(any(stage["errors"] for stage in result["stages"]))
                else:
                    phases = [phase for fixture, phase, _, _ in calls if fixture == "valid"]
                    self.assertLess(phases.index("restart_while_write_blocked"), phases.index("retry_restart"))


if __name__ == "__main__":
    unittest.main()
