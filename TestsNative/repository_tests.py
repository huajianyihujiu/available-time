import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "script"))
import check


class RepositoryTests(unittest.TestCase):
    def test_local_only(self):
        for path in ("dist/a", ".build/a", "evidence/file", "Examples/Foo.app/Info",
                     "personal.plist", ".env.local", "dir/token.pem", "../other", "/etc/file", "auth.json"):
            self.assertFalse(check.allowed(path), path)
        for path in ("Resources/Info.plist", "TestsNative/core_tests.m", "script/test.sh"):
            self.assertTrue(check.allowed(path), path)

    def test_conditional_update(self):
        with patch.object(check, "git", side_effect=lambda *a: "base" if a[-1] == "HEAD" else "old"):
            request = check.lease("base", "new", ["a"], ["a"])
            self.assertEqual(request["expected_sha"], "base")
            self.assertEqual(request["branch_name"], "main")
            self.assertIs(request["force"], False)
            for args in [("other", "new", ["a"], ["a"]), ("base", "old", ["a"], ["a"]),
                         ("base", "new", ["a", "b"], ["a"]), ("base", "new", [], []),
                         ("base", "new", ["evidence/x"], ["evidence/x"])]:
                with self.assertRaises(ValueError):
                    check.lease(*args)

    def test_readback(self):
        for output in (["new", "new", "tree", "old"], ["stale", "new"], ["new", "stale"],
                       ["new", "new", "wrong"], ["new", "new", "tree", "other"]):
            with patch.object(check, "git", side_effect=output):
                if output[-1] == "old":
                    check.verify("new", "tree", "old")
                else:
                    with self.assertRaises(ValueError):
                        check.verify("new", "tree", "old")

    def test_context(self):
        with tempfile.TemporaryDirectory() as td:
            d = Path(td)
            shutil.copytree(ROOT / "Resources", d / "Resources")
            for name in check.LICENSE_FILES:
                shutil.copyfile(ROOT / name, d / name)
            check.lint(d)
            (d / "SourcesNative").mkdir()
            unit = d / "SourcesNative/main.m"
            unit.write_text("NSURLSession *client;")
            with self.assertRaises(ValueError):
                check.lint(d)
            unit.unlink()
            for name in ("nested/AGENTS.md", ".agents/skills/x/SKILL.md", "AGENTS.override.md",
                         "AGENTS.md", ".codex/rules/x.rules"):
                f = d / name
                f.parent.mkdir(parents=True, exist_ok=True)
                f.write_text("字" * 60)
                with self.assertRaises(ValueError):
                    check.lint(d)
                f.unlink()

    def test_context_references_resolve_from_app_root(self):
        with tempfile.TemporaryDirectory() as td:
            d = Path(td)
            shutil.copytree(ROOT / "Resources", d / "Resources")
            for name in check.LICENSE_FILES:
                shutil.copyfile(ROOT / name, d / name)
            root = d / "AGENTS.md"
            root.write_text("Read .agents/rules/project.md.")
            with self.assertRaisesRegex(ValueError, "unavailable project"):
                check.lint(d)
            folder = d / ".agents/rules"
            folder.mkdir(parents=True)
            (folder / "project.md").touch()
            check.lint(d)
            root.write_text("Read ../../.agents/rules/project.md.")
            with self.assertRaisesRegex(ValueError, "unavailable project"):
                check.lint(d)

    def test_plan_matches_effects(self):
        with tempfile.TemporaryDirectory() as td:
            d = Path(td)
            script = d / "script/build_and_run.sh"
            script.parent.mkdir()
            shutil.copy2(ROOT / "script/build_and_run.sh", script)
            for name in ("pkill", "xcrun"):
                shim = d / name
                shim.write_text('#!/bin/sh\necho "' + name + ' $*" >> trace\nexit 42\n')
                shim.chmod(0o700)
            env = dict(PATH=f"{d}:/usr/bin:/bin")
            trace = d / "trace"
            for mode in ("run", "--build", "--verify", "--preview", "--debug", "--logs", "--telemetry"):
                plan = json.loads(subprocess.check_output([script, "--plan", mode], env=env))
                self.assertFalse(trace.exists() or (d / ".build").exists() or (d / "dist").exists())
                self.assertEqual(subprocess.run([script, mode], env=env).returncode, 42)
                lines = trace.read_text().splitlines()
                self.assertEqual(lines[0] == "pkill -x AvailableTime", mode != "--build")
                self.assertEqual(plan["stops_process"], int(mode != "--build"))
                self.assertIn("SourcesNative/TimeCore.m", lines[-1])
                self.assertNotIn("experiments/", lines[-1])
                trace.unlink()
                shutil.rmtree(d / ".build")
            self.assertEqual(subprocess.run([script, "--invalid"], env=env, stderr=subprocess.PIPE).returncode, 2)
            self.assertFalse(trace.exists())


if __name__ == "__main__":
    unittest.main()
